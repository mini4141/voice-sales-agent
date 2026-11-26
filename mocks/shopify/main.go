// Mock Shopify Admin GraphQL server: products(first, after) with cursor pagination,
// plus a trigger that changes a price and fires a signed products/update webhook.
package main

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"strconv"
	"sync"
)

type product struct {
	ID       int     `json:"id"`
	Slug     string  `json:"slug"`
	Title    string  `json:"title"`
	Category string  `json:"category"`
	Price    float64 `json:"price"`
	Currency string  `json:"currency"`
	Desc     string  `json:"description"`
	InStock  bool    `json:"inStock"`
}

var (
	mu       sync.Mutex
	products []product
	maxPage  = 25 // server-side page cap, so a 40-product catalogue needs two pages
)

func env(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}

func main() {
	raw, err := os.ReadFile(env("CATALOG_PATH", "/data/products.json"))
	if err != nil {
		log.Fatal(err)
	}
	if err := json.Unmarshal(raw, &products); err != nil {
		log.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { fmt.Fprint(w, `{"status":"ok"}`) })
	mux.HandleFunc("POST /admin/api/2025-01/graphql.json", graphql)
	mux.HandleFunc("POST /admin/simulate/products-update", simulate)
	log.Println("mock shopify listening :" + env("PORT", "8089"))
	log.Fatal(http.ListenAndServe(":"+env("PORT", "8089"), mux))
}

func storeBase() string { return env("STORE_BASE", "https://demo.myshopify.com") }

func graphql(w http.ResponseWriter, r *http.Request) {
	if r.Header.Get("X-Shopify-Access-Token") == "" {
		http.Error(w, `{"errors":"[API] Invalid API key or access token"}`, http.StatusUnauthorized)
		return
	}
	var req struct {
		Variables struct {
			First int    `json:"first"`
			After string `json:"after"`
		} `json:"variables"`
	}
	_ = json.NewDecoder(r.Body).Decode(&req)
	first := req.Variables.First
	if first <= 0 || first > maxPage {
		first = maxPage
	}
	start := 0
	if req.Variables.After != "" {
		start, _ = strconv.Atoi(req.Variables.After)
	}
	mu.Lock()
	defer mu.Unlock()
	end := start + first
	if end > len(products) {
		end = len(products)
	}
	var edges []map[string]any
	for i := start; i < end; i++ {
		p := products[i]
		inv := 0
		if p.InStock {
			inv = 12
		}
		edges = append(edges, map[string]any{"cursor": strconv.Itoa(i + 1), "node": map[string]any{
			"id": fmt.Sprintf("gid://shopify/Product/%d", p.ID), "title": p.Title, "description": p.Desc, "productType": p.Category,
			"handle": p.Slug, "onlineStoreUrl": fmt.Sprintf("%s/products/%s.html", storeBase(), p.Slug), "totalInventory": inv,
			"featuredImage": map[string]string{"url": fmt.Sprintf("%s/img/%s.svg", storeBase(), p.Slug)},
			"priceRangeV2":  map[string]any{"minVariantPrice": map[string]string{"amount": fmt.Sprintf("%.2f", p.Price), "currencyCode": p.Currency}},
		}})
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{"data": map[string]any{"products": map[string]any{
		"edges": edges, "pageInfo": map[string]any{"hasNextPage": end < len(products), "endCursor": strconv.Itoa(end)}}}})
}

// simulate changes a product price and POSTs a signed webhook to WEBHOOK_URL (the Rails BFF).
func simulate(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ID    int     `json:"id"`
		Price float64 `json:"price"`
		Shop  string  `json:"shop"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	mu.Lock()
	var p *product
	for i := range products {
		if products[i].ID == in.ID {
			products[i].Price = in.Price
			p = &products[i]
		}
	}
	mu.Unlock()
	if p == nil {
		http.Error(w, `{"error":"unknown product"}`, http.StatusNotFound)
		return
	}
	inv := 0
	if p.InStock {
		inv = 12
	}
	payload, _ := json.Marshal(map[string]any{"id": p.ID, "title": p.Title, "body_html": p.Desc, "product_type": p.Category, "handle": p.Slug,
		"currency": p.Currency, "store_url": fmt.Sprintf("%s/products/%s.html", storeBase(), p.Slug),
		"variants": []map[string]any{{"price": fmt.Sprintf("%.2f", p.Price), "inventory_quantity": inv}},
		"image":    map[string]string{"src": fmt.Sprintf("%s/img/%s.svg", storeBase(), p.Slug)}})
	mac := hmac.New(sha256.New, []byte(env("SHOPIFY_WEBHOOK_SECRET", "dev-shopify-webhook-secret")))
	mac.Write(payload)
	req, _ := http.NewRequest("POST", env("WEBHOOK_URL", "http://bff:3000/api/webhooks/shopify"), bytes.NewReader(payload))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Shopify-Topic", "products/update")
	shop := in.Shop
	if shop == "" {
		shop = "demo.myshopify.com"
	}
	req.Header.Set("X-Shopify-Shop-Domain", shop)
	req.Header.Set("X-Shopify-Hmac-Sha256", base64.StdEncoding.EncodeToString(mac.Sum(nil)))
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadGateway)
		return
	}
	defer resp.Body.Close()
	w.Header().Set("Content-Type", "application/json")
	fmt.Fprintf(w, `{"webhook_status":%d,"product":%d,"price":%.2f}`, resp.StatusCode, p.ID, p.Price)
}
