// Scraper: learns a merchant catalogue (colly crawl or Shopify GraphQL import),
// upserts products and asks the recommender to embed them.
package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promauto"
	"github.com/redis/go-redis/v9"

	"github.com/mini4141/voice-sales-agent/services/internal/platform"
)

var productsScraped = promauto.NewCounterVec(prometheus.CounterOpts{Name: "scraper_products_total", Help: "Products upserted"}, []string{"source"})

type server struct {
	db             *pgxpool.Pool
	rdb            *redis.Client
	recommenderURL string
	shopifyBase    string
	pageSize       int
}

type jobReq struct {
	MerchantID int64  `json:"merchant_id"`
	Type       string `json:"type"` // "crawl" | "shopify"
	URL        string `json:"url"`
	Token      string `json:"token"`
}

func (s *server) upsert(ctx context.Context, mid int64, it Item) error {
	_, err := s.db.Exec(ctx, `INSERT INTO products
		(merchant_id, external_id, title, description, price_minor, currency, category, in_stock, url, image_url, embedding)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,NULL)
		ON CONFLICT (merchant_id, external_id) DO UPDATE SET title=EXCLUDED.title, description=EXCLUDED.description,
		  price_minor=EXCLUDED.price_minor, currency=EXCLUDED.currency, category=EXCLUDED.category, in_stock=EXCLUDED.in_stock,
		  url=EXCLUDED.url, image_url=EXCLUDED.image_url, embedding=NULL, updated_at=now()`,
		mid, it.ExternalID, it.Title, it.Description, it.PriceMinor, it.Currency, it.Category, it.InStock, it.URL, it.ImageURL)
	return err
}

func (s *server) reindex(ctx context.Context, mid int64, ids []string) (int, error) {
	var out struct {
		Indexed int `json:"indexed"`
	}
	err := platform.Call(ctx, "POST", s.recommenderURL+"/index", map[string]any{"merchant_id": mid, "external_ids": ids}, &out)
	return out.Indexed, err
}

func (s *server) run(id string, req jobReq) {
	ctx := context.Background()
	key := "job:" + id
	fail := func(err error) {
		slog.Error("job failed", "job", id, "err", err)
		s.rdb.HSet(ctx, key, "status", "failed", "error", err.Error())
	}
	s.rdb.HSet(ctx, key, "status", "running")
	onItem := func(src string) func(Item) {
		return func(it Item) {
			if err := s.upsert(ctx, req.MerchantID, it); err != nil {
				slog.Error("upsert", "err", err)
				return
			}
			productsScraped.WithLabelValues(src).Inc()
			s.rdb.HIncrBy(ctx, key, "found", 1)
		}
	}
	var err error
	if req.Type == "shopify" {
		err = importShopify(ctx, s.shopifyBase, req.Token, s.pageSize, onItem("shopify"))
	} else {
		err = crawl(req.URL, onItem("crawl"))
	}
	if err != nil {
		fail(err)
		return
	}
	s.rdb.HSet(ctx, key, "status", "indexing")
	if _, err := s.reindex(ctx, req.MerchantID, nil); err != nil {
		fail(err)
		return
	}
	var indexed int
	_ = s.db.QueryRow(ctx, `SELECT count(embedding) FROM products WHERE merchant_id=$1`, req.MerchantID).Scan(&indexed)
	s.rdb.HSet(ctx, key, "status", "done", "indexed", indexed)
	slog.Info("job done", "job", id, "merchant_id", req.MerchantID, "indexed", indexed)
}

func (s *server) createJob(w http.ResponseWriter, r *http.Request) {
	var req jobReq
	if platform.Decode(r, &req) != nil || req.MerchantID == 0 || (req.Type == "crawl" && req.URL == "") {
		platform.JSON(w, 400, map[string]string{"error": "merchant_id, type and url required"})
		return
	}
	if req.Type == "" {
		req.Type = "crawl"
	}
	b := make([]byte, 6)
	_, _ = rand.Read(b)
	id := hex.EncodeToString(b)
	ctx := r.Context()
	s.rdb.HSet(ctx, "job:"+id, "id", id, "merchant_id", req.MerchantID, "type", req.Type, "status", "queued", "found", 0, "indexed", 0,
		"started_at", time.Now().UTC().Format(time.RFC3339))
	s.rdb.Expire(ctx, "job:"+id, 24*time.Hour)
	s.rdb.Set(ctx, fmt.Sprintf("merchant:%d:job", req.MerchantID), id, 24*time.Hour)
	go s.run(id, req) // detached from the request context on purpose
	platform.JSON(w, 202, map[string]string{"job_id": id})
}

func (s *server) jobView(ctx context.Context, id string) map[string]any {
	h, err := s.rdb.HGetAll(ctx, "job:"+id).Result()
	if err != nil || len(h) == 0 {
		return nil
	}
	found, _ := strconv.Atoi(h["found"])
	indexed, _ := strconv.Atoi(h["indexed"])
	return map[string]any{"id": id, "type": h["type"], "status": h["status"], "found": found, "indexed": indexed, "error": h["error"]}
}

func (s *server) getJob(w http.ResponseWriter, r *http.Request) {
	if v := s.jobView(r.Context(), r.PathValue("id")); v != nil {
		platform.JSON(w, 200, v)
		return
	}
	platform.JSON(w, 404, map[string]string{"error": "not found"})
}

func (s *server) latestJob(w http.ResponseWriter, r *http.Request) {
	id, err := s.rdb.Get(r.Context(), "merchant:"+r.PathValue("mid")+":job").Result()
	if err == nil {
		if v := s.jobView(r.Context(), id); v != nil {
			platform.JSON(w, 200, v)
			return
		}
	}
	platform.JSON(w, 404, map[string]string{"error": "no job"})
}

// productsUpdate handles a Shopify products/update webhook forwarded by the BFF.
func (s *server) productsUpdate(w http.ResponseWriter, r *http.Request) {
	var in struct {
		MerchantID int64          `json:"merchant_id"`
		Product    webhookProduct `json:"product"`
	}
	if platform.Decode(r, &in) != nil || in.MerchantID == 0 || in.Product.ID == 0 {
		platform.JSON(w, 400, map[string]string{"error": "merchant_id and product required"})
		return
	}
	it := in.Product.item()
	if err := s.upsert(r.Context(), in.MerchantID, it); err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	productsScraped.WithLabelValues("webhook").Inc()
	n, err := s.reindex(r.Context(), in.MerchantID, []string{it.ExternalID})
	if err != nil {
		platform.JSON(w, 502, map[string]string{"error": err.Error()})
		return
	}
	slog.InfoContext(r.Context(), "webhook reindexed", "external_id", it.ExternalID, "price_minor", it.PriceMinor)
	platform.JSON(w, 200, map[string]any{"external_id": it.ExternalID, "price_minor": it.PriceMinor, "reindexed": n})
}

func main() {
	platform.NewLogger("scraper")
	ctx := context.Background()
	defer platform.InitTracing(ctx, "scraper")(ctx)
	db, err := platform.NewPool(ctx)
	if err != nil {
		slog.Error("db", "err", err)
		os.Exit(1)
	}
	size, _ := strconv.Atoi(platform.Env("SHOPIFY_PAGE_SIZE", "50"))
	s := &server{db: db, rdb: platform.NewRedis(), recommenderURL: platform.Env("RECOMMENDER_URL", "http://recommender:8082"),
		shopifyBase: platform.Env("SHOPIFY_API_BASE", "http://mock-shopify:8089"), pageSize: size}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /jobs", s.createJob)
	mux.HandleFunc("GET /jobs/{id}", s.getJob)
	mux.HandleFunc("GET /merchants/{mid}/job", s.latestJob)
	mux.HandleFunc("POST /webhooks/products-update", s.productsUpdate)
	platform.Serve("scraper", platform.Env("PORT", "8081"), mux)
}
