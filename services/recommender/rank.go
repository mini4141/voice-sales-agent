package main

import (
	"fmt"
	"sort"
)

// Product is the catalogue row returned to callers.
type Product struct {
	ID          int64   `json:"id"`
	ExternalID  string  `json:"external_id"`
	Title       string  `json:"title"`
	Description string  `json:"description"`
	PriceMinor  int64   `json:"price_minor"`
	Currency    string  `json:"currency"`
	Category    string  `json:"category"`
	InStock     bool    `json:"in_stock"`
	URL         string  `json:"url"`
	ImageURL    string  `json:"image_url"`
	Score       float64 `json:"score,omitempty"`
	Reason      string  `json:"reason,omitempty"`
}

// marginBoost is the business rule: nudge higher-margin categories up when similarity is close.
var marginBoost = map[string]float64{"accessories": 0.05, "apparel": 0.03, "cooking": 0.03, "sleeping": 0.02, "packs": 0.01, "tents": 0.01}

// rerank applies the business rules on top of vector similarity:
// out-of-stock items sink, higher-margin categories get a small boost.
func rerank(ps []Product, query string, k int) []Product {
	for i := range ps {
		p := &ps[i]
		s := p.Score + marginBoost[p.Category]
		reason := fmt.Sprintf("Matches %q", query)
		if !p.InStock {
			s -= 1
			reason += " (currently out of stock)"
		}
		p.Score, p.Reason = s, reason
	}
	sort.SliceStable(ps, func(i, j int) bool { return ps[i].Score > ps[j].Score })
	if len(ps) > k {
		ps = ps[:k]
	}
	return ps
}
