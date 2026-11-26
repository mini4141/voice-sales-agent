package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// fakeRecommender serves two tents for /recommend and a product for /products/{id}.
func fakeRecommender() *httptest.Server {
	tents := []Product{
		{ID: 11, Title: "TrailLite 2P Ultralight Tent", PriceMinor: 27800, Currency: "JPY", Category: "tents", InStock: true},
		{ID: 12, Title: "AirNest 2 Lightweight Tent", PriceMinor: 22800, Currency: "JPY", Category: "tents", InStock: true},
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /recommend", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{"products": tents})
	})
	mux.HandleFunc("GET /products/{id}", func(w http.ResponseWriter, r *http.Request) {
		for _, p := range tents {
			if r.PathValue("id") == strings.TrimSpace(jsonNum(p.ID)) {
				_ = json.NewEncoder(w).Encode(p)
				return
			}
		}
		http.NotFound(w, r)
	})
	return httptest.NewServer(mux)
}

func jsonNum(n int64) string { b, _ := json.Marshal(n); return string(b) }

func TestAgentScriptedDialogueCallsToolsInOrder(t *testing.T) {
	rec := fakeRecommender()
	defer rec.Close()
	a := &Agent{llm: mockLLM{}, recommenderURL: rec.URL, shopURL: "http://shop.test"}
	s := &Session{ID: "c1", MerchantID: 1}
	ctx := context.Background()

	var order []string
	run := func(msg string) (string, []Product, Stats) {
		text, cards, stats, calls, err := a.Run(ctx, s, msg)
		if err != nil {
			t.Fatal(err)
		}
		for _, c := range calls {
			order = append(order, c.Name)
		}
		return text, cards, stats
	}

	_, cards, st := run("I need a light tent for two people under ¥30,000")
	if len(cards) != 2 || st.Recommended != 2 {
		t.Fatalf("expected 2 cards, got %d (%+v)", len(cards), st)
	}
	text, _, st := run("add the first one to my cart")
	if st.AddToCart != 1 || !strings.Contains(text, "TrailLite") {
		t.Fatalf("add failed: %q %+v", text, st)
	}
	text, _, st = run("checkout please")
	if st.Checkout != 1 || !strings.Contains(text, "http://shop.test/checkout?cart=c1") {
		t.Fatalf("checkout failed: %q %+v", text, st)
	}
	want := "search_products,recommend,add_to_cart,get_cart,start_checkout"
	if got := strings.Join(order, ","); got != want {
		t.Fatalf("tool order\n got %s\nwant %s", got, want)
	}
}
