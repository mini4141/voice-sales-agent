package main

import (
	"context"
	"testing"
)

func TestRerankRules(t *testing.T) {
	in := []Product{
		{ID: 1, Title: "oos tent", Category: "tents", InStock: false, Score: 0.90},
		{ID: 2, Title: "tent", Category: "tents", InStock: true, Score: 0.80},
		{ID: 3, Title: "footprint", Category: "accessories", InStock: true, Score: 0.70},
	}
	out := rerank(in, "light tent", 2)
	if len(out) != 2 || out[0].ID != 2 || out[1].ID != 3 {
		t.Fatalf("want in-stock tent then accessory, got %+v", out)
	}
}

func TestHashEmbeddingPrefersTents(t *testing.T) {
	e := hashEmbedder{}
	ctx := context.Background()
	q, _ := e.Embed(ctx, "light tent for two people")
	tent, _ := e.Embed(ctx, "TrailLite 2P Ultralight Tent tents Light two-person backpacking tent")
	pot, _ := e.Embed(ctx, "Titanium Pot Set cooking Titanium cook pot with lid")
	dot := func(a, b []float32) (s float32) {
		for i := range a {
			s += a[i] * b[i]
		}
		return
	}
	if dot(q, tent) <= dot(q, pot) {
		t.Fatalf("tent should be closer than pot: %v vs %v", dot(q, tent), dot(q, pot))
	}
}

func TestRerankMarginBoostBreaksTies(t *testing.T) {
	in := []Product{{ID: 1, Category: "tents", InStock: true, Score: 0.80}, {ID: 2, Category: "accessories", InStock: true, Score: 0.80}}
	if out := rerank(in, "q", 2); out[0].ID != 2 {
		t.Fatalf("higher-margin category should win a tie, got %+v", out)
	}
}
