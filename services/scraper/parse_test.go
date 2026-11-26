package main

import (
	"os"
	"testing"
)

func TestParseJSONLDFixture(t *testing.T) {
	b, _ := os.ReadFile("testdata/jsonld.html")
	it, ok := ParseProduct("http://demo-shop/products/traillite-2p.html", b)
	if !ok || it.Title != "TrailLite 2P Ultralight Tent" || it.PriceMinor != 27800 || it.Currency != "JPY" || !it.InStock || it.Category != "tents" {
		t.Fatalf("unexpected item: %+v ok=%v", it, ok)
	}
	if it.ImageURL != "http://shop.test/img/traillite-2p.svg" {
		t.Fatalf("image: %s", it.ImageURL)
	}
}

func TestParseHTMLFallback(t *testing.T) {
	b, _ := os.ReadFile("testdata/fallback.html")
	it, ok := ParseProduct("http://demo-shop/products/compass.html", b)
	if !ok || it.Title != "Field Compass" || it.PriceMinor != 1980 || it.ExternalID != "DOS-035" {
		t.Fatalf("unexpected fallback item: %+v ok=%v", it, ok)
	}
}
