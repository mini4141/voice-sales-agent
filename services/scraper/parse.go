package main

import (
	"bytes"
	"encoding/json"
	"math"
	"net/url"
	"strconv"
	"strings"

	"github.com/PuerkitoBio/goquery"
)

// Item is a normalised catalogue product, ready to upsert.
type Item struct {
	ExternalID  string
	Title       string
	Description string
	PriceMinor  int64
	Currency    string
	Category    string
	InStock     bool
	URL         string
	ImageURL    string
}

var zeroDecimal = map[string]bool{"JPY": true, "KRW": true, "VND": true}

// toMinor converts a decimal price to minor units (JPY has none).
func toMinor(price float64, currency string) int64 {
	if zeroDecimal[strings.ToUpper(currency)] {
		return int64(math.Round(price))
	}
	return int64(math.Round(price * 100))
}

func asString(v any) string {
	switch t := v.(type) {
	case string:
		return t
	case float64:
		return strconv.FormatFloat(t, 'f', -1, 64)
	case map[string]any:
		if s, ok := t["url"]; ok {
			return asString(s)
		}
		if s, ok := t["name"]; ok {
			return asString(s)
		}
	case []any:
		if len(t) > 0 {
			return asString(t[0])
		}
	}
	return ""
}

func isProduct(m map[string]any) bool {
	switch t := m["@type"].(type) {
	case string:
		return t == "Product"
	case []any:
		for _, x := range t {
			if x == "Product" {
				return true
			}
		}
	}
	return false
}

// findProducts walks a JSON-LD value (object, array or @graph) for Product nodes.
func findProducts(v any, out *[]map[string]any) {
	switch t := v.(type) {
	case []any:
		for _, x := range t {
			findProducts(x, out)
		}
	case map[string]any:
		if isProduct(t) {
			*out = append(*out, t)
		}
		if g, ok := t["@graph"]; ok {
			findProducts(g, out)
		}
	}
}

// ParseProduct extracts a product from a page: JSON-LD first, HTML selectors as fallback.
func ParseProduct(pageURL string, html []byte) (Item, bool) {
	doc, err := goquery.NewDocumentFromReader(bytes.NewReader(html))
	if err != nil {
		return Item{}, false
	}
	base, _ := url.Parse(pageURL)
	abs := func(ref string) string {
		if ref == "" || base == nil {
			return ref
		}
		if u, err := base.Parse(ref); err == nil {
			return u.String()
		}
		return ref
	}

	var found []map[string]any
	doc.Find(`script[type="application/ld+json"]`).Each(func(_ int, s *goquery.Selection) {
		var v any
		if json.Unmarshal([]byte(s.Text()), &v) == nil {
			findProducts(v, &found)
		}
	})
	if len(found) > 0 {
		p := found[0]
		it := Item{Title: asString(p["name"]), Description: asString(p["description"]), ExternalID: asString(p["sku"]),
			Category: asString(p["category"]), URL: abs(asString(p["url"])), ImageURL: abs(asString(p["image"])), InStock: true, Currency: "JPY"}
		if it.URL == "" {
			it.URL = pageURL
		}
		offer := p["offers"]
		if arr, ok := offer.([]any); ok && len(arr) > 0 {
			offer = arr[0]
		}
		if o, ok := offer.(map[string]any); ok {
			if c := asString(o["priceCurrency"]); c != "" {
				it.Currency = c
			}
			price, _ := strconv.ParseFloat(asString(o["price"]), 64)
			it.PriceMinor = toMinor(price, it.Currency)
			it.InStock = !strings.Contains(asString(o["availability"]), "OutOfStock")
		}
		if it.ExternalID == "" {
			it.ExternalID = it.URL
		}
		return it, it.Title != ""
	}

	// HTML fallback selectors.
	root := doc.Find(".product").First()
	title := strings.TrimSpace(doc.Find("h1.product-title").First().Text())
	if root.Length() == 0 || title == "" {
		return Item{}, false
	}
	priceEl := doc.Find(".price").First()
	amount, _ := strconv.ParseFloat(priceEl.AttrOr("data-amount", ""), 64)
	cur := priceEl.AttrOr("data-currency", "JPY")
	img, _ := doc.Find("img.product-image").First().Attr("src")
	sku := root.AttrOr("data-sku", "")
	if sku == "" {
		sku = pageURL
	}
	return Item{ExternalID: sku, Title: title, Description: strings.TrimSpace(doc.Find(".description").First().Text()),
		PriceMinor: toMinor(amount, cur), Currency: cur, Category: strings.TrimSpace(doc.Find(".category").First().Text()),
		InStock: !strings.Contains(strings.ToLower(doc.Find(".stock").First().Text()), "out of stock"),
		URL: pageURL, ImageURL: abs(img)}, true
}
