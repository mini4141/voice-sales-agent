package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/gocolly/colly/v2"

	"github.com/mini4141/voice-sales-agent/services/internal/platform"
)

// crawl walks a shop with colly (depth + rate limited, robots.txt respected)
// and calls onItem for every product page it can parse.
func crawl(startURL string, onItem func(Item)) error {
	u, err := url.Parse(startURL)
	if err != nil || u.Host == "" {
		return fmt.Errorf("bad url %q", startURL)
	}
	c := colly.NewCollector(colly.AllowedDomains(u.Hostname()), colly.MaxDepth(3), colly.Async(true), colly.UserAgent("voice-sales-agent-crawler/1.0"))
	c.IgnoreRobotsTxt = false // always respect robots.txt
	if err := c.Limit(&colly.LimitRule{DomainGlob: "*", Parallelism: 2, Delay: 50 * time.Millisecond}); err != nil {
		return err
	}
	c.OnHTML("a[href]", func(e *colly.HTMLElement) { _ = e.Request.Visit(e.Request.AbsoluteURL(e.Attr("href"))) })
	c.OnResponse(func(r *colly.Response) {
		if !strings.Contains(r.Request.URL.Path, "/products/") {
			return
		}
		if it, ok := ParseProduct(r.Request.URL.String(), r.Body); ok {
			onItem(it)
		}
	})
	var firstErr error
	c.OnError(func(r *colly.Response, err error) {
		if r.Request.URL.String() == startURL {
			firstErr = err
		}
	})
	if err := c.Visit(startURL); err != nil {
		return err
	}
	c.Wait()
	return firstErr
}

// ---- Shopify Admin GraphQL (mock) ----

const productsQuery = `query Products($first:Int!,$after:String){products(first:$first,after:$after){
edges{cursor node{id title description productType handle onlineStoreUrl totalInventory
featuredImage{url} priceRangeV2{minVariantPrice{amount currencyCode}}}}
pageInfo{hasNextPage endCursor}}}`

type gqlResp struct {
	Data struct {
		Products struct {
			Edges []struct {
				Node struct {
					ID             string `json:"id"`
					Title          string `json:"title"`
					Description    string `json:"description"`
					ProductType    string `json:"productType"`
					OnlineStoreURL string `json:"onlineStoreUrl"`
					TotalInventory int    `json:"totalInventory"`
					FeaturedImage  struct {
						URL string `json:"url"`
					} `json:"featuredImage"`
					PriceRangeV2 struct {
						Min struct {
							Amount   string `json:"amount"`
							Currency string `json:"currencyCode"`
						} `json:"minVariantPrice"`
					} `json:"priceRangeV2"`
				} `json:"node"`
			} `json:"edges"`
			PageInfo struct {
				HasNext bool   `json:"hasNextPage"`
				End     string `json:"endCursor"`
			} `json:"pageInfo"`
		} `json:"products"`
	} `json:"data"`
}

// importShopify pages through products(first:N) following cursors.
func importShopify(ctx context.Context, apiBase, token string, pageSize int, onItem func(Item)) error {
	after := ""
	for {
		vars := map[string]any{"first": pageSize}
		if after != "" {
			vars["after"] = after
		}
		var resp gqlResp
		if err := shopifyPost(ctx, apiBase, token, map[string]any{"query": productsQuery, "variables": vars}, &resp); err != nil {
			return err
		}
		for _, e := range resp.Data.Products.Edges {
			n := e.Node
			price, _ := strconv.ParseFloat(n.PriceRangeV2.Min.Amount, 64)
			onItem(Item{ExternalID: "shopify:" + gidNum(n.ID), Title: n.Title, Description: n.Description, Category: n.ProductType,
				PriceMinor: toMinor(price, n.PriceRangeV2.Min.Currency), Currency: n.PriceRangeV2.Min.Currency, InStock: n.TotalInventory > 0,
				URL: n.OnlineStoreURL, ImageURL: n.FeaturedImage.URL})
		}
		if !resp.Data.Products.PageInfo.HasNext {
			return nil
		}
		after = resp.Data.Products.PageInfo.End
	}
}

func gidNum(gid string) string { return gid[strings.LastIndex(gid, "/")+1:] }

func shopifyPost(ctx context.Context, apiBase, token string, body, out any) error {
	b, _ := json.Marshal(body)
	return platform.PostJSON(ctx, apiBase+"/admin/api/2025-01/graphql.json", map[string]string{"X-Shopify-Access-Token": token}, b, out)
}

// webhookProduct is the REST payload of a Shopify products/update webhook.
type webhookProduct struct {
	ID          int64  `json:"id"`
	Title       string `json:"title"`
	BodyHTML    string `json:"body_html"`
	ProductType string `json:"product_type"`
	Handle      string `json:"handle"`
	Currency    string `json:"currency"`
	Variants    []struct {
		Price             string `json:"price"`
		InventoryQuantity int    `json:"inventory_quantity"`
	} `json:"variants"`
	Image struct {
		Src string `json:"src"`
	} `json:"image"`
	StoreURL string `json:"store_url"`
}

func (w webhookProduct) item() Item {
	cur := w.Currency
	if cur == "" {
		cur = "JPY"
	}
	var price float64
	stock := 0
	if len(w.Variants) > 0 {
		price, _ = strconv.ParseFloat(w.Variants[0].Price, 64)
		stock = w.Variants[0].InventoryQuantity
	}
	return Item{ExternalID: "shopify:" + strconv.FormatInt(w.ID, 10), Title: w.Title, Description: w.BodyHTML, Category: w.ProductType,
		PriceMinor: toMinor(price, cur), Currency: cur, InStock: stock > 0, URL: w.StoreURL, ImageURL: w.Image.Src}
}
