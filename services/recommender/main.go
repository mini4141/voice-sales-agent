// Recommender: embeds the catalogue into pgvector and answers ranked, cached recommendations.
package main

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promauto"
	"github.com/redis/go-redis/v9"

	"github.com/mini4141/voice-sales-agent/services/internal/platform"
)

var cacheTotal = promauto.NewCounterVec(prometheus.CounterOpts{Name: "recommender_cache_total", Help: "Recommendation cache lookups"}, []string{"result"})

type server struct {
	db  *pgxpool.Pool
	rdb *redis.Client
	emb Embedder
}

type recReq struct {
	MerchantID int64  `json:"merchant_id"`
	Query      string `json:"query"`
	Filters    struct {
		MaxPrice int64  `json:"max_price"`
		Category string `json:"category"`
	} `json:"filters"`
	K    int    `json:"k"`
	Mode string `json:"mode"` // "recommend" (default: rerank + cache) or "search" (raw similarity)
}

const cols = "id, external_id, title, description, price_minor, currency, coalesce(category,''), in_stock, coalesce(url,''), coalesce(image_url,'')"

func scan(rows pgx.Rows, withScore bool) ([]Product, error) {
	defer rows.Close()
	var out []Product
	for rows.Next() {
		var p Product
		dst := []any{&p.ID, &p.ExternalID, &p.Title, &p.Description, &p.PriceMinor, &p.Currency, &p.Category, &p.InStock, &p.URL, &p.ImageURL}
		if withScore {
			dst = append(dst, &p.Score)
		}
		if err := rows.Scan(dst...); err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

func vecLit(v []float32) string {
	var b strings.Builder
	b.WriteByte('[')
	for i, x := range v {
		if i > 0 {
			b.WriteByte(',')
		}
		b.WriteString(strconv.FormatFloat(float64(x), 'f', 6, 32))
	}
	b.WriteByte(']')
	return b.String()
}

func (s *server) recommend(w http.ResponseWriter, r *http.Request) {
	var req recReq
	if platform.Decode(r, &req) != nil || req.MerchantID == 0 || req.Query == "" {
		platform.JSON(w, 400, map[string]string{"error": "merchant_id and query required"})
		return
	}
	if req.K <= 0 || req.K > 20 {
		req.K = 3
	}
	ctx := r.Context()
	cacheable := req.Mode != "search"
	var key string
	if cacheable {
		ver, _ := s.rdb.Get(ctx, fmt.Sprintf("rec:ver:%d", req.MerchantID)).Result()
		sum := sha1.Sum([]byte(fmt.Sprintf("%s|%s|%d|%s|%d", ver, strings.ToLower(req.Query), req.Filters.MaxPrice, req.Filters.Category, req.K)))
		key = fmt.Sprintf("rec:%d:%s", req.MerchantID, hex.EncodeToString(sum[:8]))
		if raw, err := s.rdb.Get(ctx, key).Bytes(); err == nil {
			cacheTotal.WithLabelValues("hit").Inc()
			slog.InfoContext(ctx, "cache", "result", "hit", "key", key, "query", req.Query)
			var ps []Product
			_ = json.Unmarshal(raw, &ps)
			platform.JSON(w, 200, map[string]any{"products": ps, "cached": true})
			return
		}
		cacheTotal.WithLabelValues("miss").Inc()
		slog.InfoContext(ctx, "cache", "result", "miss", "key", key, "query", req.Query)
	}
	qv, err := s.emb.Embed(ctx, req.Query)
	if err != nil {
		platform.JSON(w, 502, map[string]string{"error": "embed: " + err.Error()})
		return
	}
	// Filtered HNSW cosine search. Over-fetch so the business re-rank has room to work.
	rows, err := s.db.Query(ctx, `SELECT `+cols+`, 1 - (embedding <=> $2::vector) AS score
		FROM products
		WHERE merchant_id = $1 AND embedding IS NOT NULL
		  AND ($3::bigint = 0 OR price_minor <= $3)
		  AND ($4::text = '' OR category = $4)
		ORDER BY embedding <=> $2::vector LIMIT $5`,
		req.MerchantID, vecLit(qv), req.Filters.MaxPrice, req.Filters.Category, req.K*4)
	if err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	ps, err := scan(rows, true)
	if err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	if req.Mode == "search" {
		if len(ps) > req.K {
			ps = ps[:req.K]
		}
	} else {
		ps = rerank(ps, req.Query, req.K)
		if b, err := json.Marshal(ps); err == nil {
			s.rdb.Set(ctx, key, b, 5*time.Minute)
		}
	}
	platform.JSON(w, 200, map[string]any{"products": ps, "cached": false})
}

// index embeds products that have no embedding yet (or only the given external ids).
func (s *server) index(w http.ResponseWriter, r *http.Request) {
	var req struct {
		MerchantID  int64    `json:"merchant_id"`
		ExternalIDs []string `json:"external_ids"`
	}
	if platform.Decode(r, &req) != nil || req.MerchantID == 0 {
		platform.JSON(w, 400, map[string]string{"error": "merchant_id required"})
		return
	}
	ctx := r.Context()
	rows, err := s.db.Query(ctx, `SELECT id, title, coalesce(category,''), description FROM products
		WHERE merchant_id=$1 AND (embedding IS NULL OR (cardinality($2::text[]) > 0 AND external_id = ANY($2)))`,
		req.MerchantID, req.ExternalIDs)
	if err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	type row struct {
		id             int64
		title, cat, de string
	}
	var todo []row
	for rows.Next() {
		var x row
		if err := rows.Scan(&x.id, &x.title, &x.cat, &x.de); err == nil {
			todo = append(todo, x)
		}
	}
	rows.Close()
	n := 0
	for _, x := range todo {
		v, err := s.emb.Embed(ctx, x.title+" "+x.title+" "+x.cat+" "+x.de)
		if err != nil {
			platform.JSON(w, 502, map[string]string{"error": "embed: " + err.Error()})
			return
		}
		if _, err := s.db.Exec(ctx, `UPDATE products SET embedding=$1::vector, updated_at=now() WHERE id=$2`, vecLit(v), x.id); err != nil {
			platform.JSON(w, 500, map[string]string{"error": err.Error()})
			return
		}
		n++
	}
	s.rdb.Incr(ctx, fmt.Sprintf("rec:ver:%d", req.MerchantID)) // invalidates cached recommendations
	slog.InfoContext(ctx, "indexed", "merchant_id", req.MerchantID, "count", n)
	platform.JSON(w, 200, map[string]int{"indexed": n})
}

func (s *server) list(w http.ResponseWriter, r *http.Request) {
	mid, _ := strconv.ParseInt(r.URL.Query().Get("merchant_id"), 10, 64)
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	offset, _ := strconv.Atoi(r.URL.Query().Get("offset"))
	if limit <= 0 || limit > 200 {
		limit = 50
	}
	rows, err := s.db.Query(r.Context(), `SELECT `+cols+` FROM products WHERE merchant_id=$1 ORDER BY id LIMIT $2 OFFSET $3`, mid, limit, offset)
	if err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	ps, err := scan(rows, false)
	if err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	var total, indexed int
	_ = s.db.QueryRow(r.Context(), `SELECT count(*), count(embedding) FROM products WHERE merchant_id=$1`, mid).Scan(&total, &indexed)
	platform.JSON(w, 200, map[string]any{"products": ps, "total": total, "indexed": indexed})
}

func (s *server) get(w http.ResponseWriter, r *http.Request) {
	mid, _ := strconv.ParseInt(r.URL.Query().Get("merchant_id"), 10, 64)
	id, _ := strconv.ParseInt(r.PathValue("id"), 10, 64)
	rows, err := s.db.Query(r.Context(), `SELECT `+cols+` FROM products WHERE merchant_id=$1 AND id=$2`, mid, id)
	if err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	ps, _ := scan(rows, false)
	if len(ps) == 0 {
		platform.JSON(w, 404, map[string]string{"error": "not found"})
		return
	}
	platform.JSON(w, 200, ps[0])
}

func main() {
	platform.NewLogger("recommender")
	ctx := context.Background()
	defer platform.InitTracing(ctx, "recommender")(ctx)
	db, err := platform.NewPool(ctx)
	if err != nil {
		slog.Error("db", "err", err)
		os.Exit(1)
	}
	var emb Embedder = hashEmbedder{}
	if platform.Env("EMBED_PROVIDER", "hash") == "bedrock" {
		b, err := newBedrockEmbedder(ctx, platform.Env("AWS_REGION", "ap-southeast-2"), platform.Env("BEDROCK_EMBED_MODEL_ID", "amazon.titan-embed-text-v2:0"))
		if err != nil {
			slog.Error("bedrock", "err", err)
			os.Exit(1)
		}
		emb = b
	}
	s := &server{db: db, rdb: platform.NewRedis(), emb: emb}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /recommend", s.recommend)
	mux.HandleFunc("POST /index", s.index)
	mux.HandleFunc("GET /products", s.list)
	mux.HandleFunc("GET /products/{id}", s.get)
	platform.Serve("recommender", platform.Env("PORT", "8082"), mux)
}
