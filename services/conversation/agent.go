package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"strings"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promauto"

	"github.com/mini4141/voice-sales-agent/services/internal/platform"
)

const maxToolIterations = 4

var toolCalls = promauto.NewCounterVec(prometheus.CounterOpts{Name: "agent_tool_calls_total", Help: "Agent tool invocations"}, []string{"tool"})

// Product mirrors the recommender payload (the fields the agent and widget need).
type Product struct {
	ID         int64  `json:"id"`
	Title      string `json:"title"`
	PriceMinor int64  `json:"price_minor"`
	Currency   string `json:"currency"`
	Category   string `json:"category"`
	InStock    bool   `json:"in_stock"`
	URL        string `json:"url"`
	ImageURL   string `json:"image_url"`
	Reason     string `json:"reason,omitempty"`
}

type CartItem struct {
	ProductID  int64  `json:"product_id"`
	Title      string `json:"title"`
	PriceMinor int64  `json:"price_minor"`
	Currency   string `json:"currency"`
	ImageURL   string `json:"image_url"`
	Qty        int    `json:"qty"`
}

type Persona struct {
	Name     string `json:"name"`
	Tone     string `json:"tone"`
	Language string `json:"language"`
}

// Session is the per-conversation state kept in Redis (24h TTL).
type Session struct {
	ID         string     `json:"id"`
	MerchantID int64      `json:"merchant_id"`
	Persona    Persona    `json:"persona"`
	History    []Message  `json:"history"`
	Cart       []CartItem `json:"cart"`
}

func (s *Session) cartTotal() (total int64, count int) {
	for _, i := range s.Cart {
		total += i.PriceMinor * int64(i.Qty)
		count += i.Qty
	}
	return
}

// Stats are the per-turn counters flushed to the conversations table.
type Stats struct{ Recommended, AddToCart, Checkout int }

func systemPrompt(s *Session) string {
	p := s.Persona
	if p.Name == "" {
		p.Name = "Aki"
	}
	if p.Tone == "" {
		p.Tone = "friendly"
	}
	if p.Language == "" {
		p.Language = "en"
	}
	return fmt.Sprintf(`You are %s, a %s sales assistant for an online shop. Language: %s.
Policies: only recommend products returned by tools; never invent products or prices; keep answers under 3 sentences;
use search_products then recommend to find items, add_to_cart when the shopper asks to buy or add, and start_checkout when they want to pay.
Prices are in JPY. Be honest about stock.`, p.Name, p.Tone, p.Language)
}

func toolDefs() []ToolDef {
	obj := func(props map[string]any, req ...string) map[string]any {
		return map[string]any{"type": "object", "properties": props, "required": req}
	}
	filters := map[string]any{"type": "object", "properties": map[string]any{
		"max_price": map[string]any{"type": "integer", "description": "maximum price in JPY"},
		"category":  map[string]any{"type": "string"}}}
	return []ToolDef{
		{"search_products", "Search the catalogue by free text and optional filters.", obj(map[string]any{"query": map[string]any{"type": "string"}, "filters": filters}, "query")},
		{"get_product", "Get one product by id.", obj(map[string]any{"id": map[string]any{"type": "integer"}}, "id")},
		{"recommend", "Get the top ranked recommendations for the shopper's need; shows product cards.", obj(map[string]any{"context": map[string]any{"type": "string"}, "filters": filters}, "context")},
		{"add_to_cart", "Add a product to the cart.", obj(map[string]any{"product_id": map[string]any{"type": "integer"}, "qty": map[string]any{"type": "integer"}}, "product_id")},
		{"get_cart", "Show the current cart.", obj(map[string]any{})},
		{"start_checkout", "Start checkout for the current cart.", obj(map[string]any{})},
	}
}

// Agent runs the tool-use loop.
type Agent struct {
	llm            LLM
	recommenderURL string
	shopURL        string
}

type turn struct {
	a     *Agent
	s     *Session
	stats Stats
	cards []Product
	calls []ToolCall
}

func num(v any) int64 {
	switch t := v.(type) {
	case float64:
		return int64(t)
	case int64:
		return t
	case int:
		return int64(t)
	case json.Number:
		n, _ := t.Int64()
		return n
	}
	return 0
}

func filtersOf(args map[string]any) (maxPrice int64, category string) {
	if f, ok := args["filters"].(map[string]any); ok {
		maxPrice = num(f["max_price"])
		category, _ = f["category"].(string)
	}
	return
}

func (t *turn) fetch(ctx context.Context, id int64) (Product, error) {
	var p Product
	err := platform.Call(ctx, "GET", fmt.Sprintf("%s/products/%d?merchant_id=%d", t.a.recommenderURL, id, t.s.MerchantID), nil, &p)
	return p, err
}

func (t *turn) search(ctx context.Context, query, mode string, args map[string]any, k int) ([]Product, error) {
	maxPrice, cat := filtersOf(args)
	body := map[string]any{"merchant_id": t.s.MerchantID, "query": query, "k": k, "mode": mode,
		"filters": map[string]any{"max_price": maxPrice, "category": cat}}
	var out struct {
		Products []Product `json:"products"`
	}
	err := platform.Call(ctx, "POST", t.a.recommenderURL+"/recommend", body, &out)
	return out.Products, err
}

func (s *Session) addToCart(p Product, qty int) int64 {
	if qty <= 0 {
		qty = 1
	}
	for i := range s.Cart {
		if s.Cart[i].ProductID == p.ID {
			s.Cart[i].Qty += qty
			total, _ := s.cartTotal()
			return total
		}
	}
	s.Cart = append(s.Cart, CartItem{ProductID: p.ID, Title: p.Title, PriceMinor: p.PriceMinor, Currency: p.Currency, ImageURL: p.ImageURL, Qty: qty})
	total, _ := s.cartTotal()
	return total
}

// dispatch executes one tool call and returns a JSON-serialisable result.
func (t *turn) dispatch(ctx context.Context, c ToolCall) any {
	toolCalls.WithLabelValues(c.Name).Inc()
	slog.InfoContext(ctx, "tool_call", "tool", c.Name, "args", c.Args, "conversation_id", t.s.ID)
	switch c.Name {
	case "search_products":
		q, _ := c.Args["query"].(string)
		ps, err := t.search(ctx, q, "search", c.Args, 5)
		if err != nil {
			return map[string]string{"error": err.Error()}
		}
		return map[string]any{"products": ps}
	case "recommend":
		q, _ := c.Args["context"].(string)
		ps, err := t.search(ctx, q, "recommend", c.Args, 3)
		if err != nil {
			return map[string]string{"error": err.Error()}
		}
		t.cards = ps
		t.stats.Recommended += len(ps)
		return map[string]any{"products": ps}
	case "get_product":
		p, err := t.fetch(ctx, num(c.Args["id"]))
		if err != nil {
			return map[string]string{"error": "product not found"}
		}
		return p
	case "add_to_cart":
		p, err := t.fetch(ctx, num(c.Args["product_id"]))
		if err != nil {
			return map[string]string{"error": "product not found"}
		}
		if !p.InStock {
			return map[string]string{"error": "out of stock"}
		}
		total := t.s.addToCart(p, int(num(c.Args["qty"])))
		t.stats.AddToCart++
		return map[string]any{"added": true, "title": p.Title, "cart_total_minor": total}
	case "get_cart":
		total, n := t.s.cartTotal()
		return map[string]any{"items": t.s.Cart, "count": n, "total_minor": total}
	case "start_checkout":
		total, n := t.s.cartTotal()
		if n == 0 {
			return map[string]string{"error": "cart is empty"}
		}
		t.stats.Checkout = 1
		return map[string]any{"checkout_url": fmt.Sprintf("%s/checkout?cart=%s", strings.TrimRight(t.a.shopURL, "/"), t.s.ID), "total_minor": total, "items": n}
	}
	return map[string]string{"error": "unknown tool"}
}

// Run executes one user turn and returns the final text, product cards and counters.
func (a *Agent) Run(ctx context.Context, s *Session, user string) (text string, cards []Product, stats Stats, calls []ToolCall, err error) {
	t := &turn{a: a, s: s}
	s.History = append(s.History, Message{Role: "user", Text: user})
	system := systemPrompt(s)
	for i := 0; i < maxToolIterations; i++ {
		res, gerr := timed(ctx, a.llm, system, s.History, toolDefs())
		if gerr != nil {
			return "", nil, t.stats, t.calls, gerr
		}
		if len(res.ToolCalls) == 0 {
			text = res.Text
			break
		}
		s.History = append(s.History, Message{Role: "assistant", Text: res.Text, ToolCalls: res.ToolCalls})
		for _, c := range res.ToolCalls {
			t.calls = append(t.calls, c)
			b, _ := json.Marshal(t.dispatch(ctx, c))
			s.History = append(s.History, Message{Role: "tool", ToolCallID: c.ID, ToolName: c.Name, Text: string(b)})
		}
	}
	if text == "" {
		text = "Sorry, I could not finish that. Could you rephrase what you are looking for?"
	}
	s.History = append(s.History, Message{Role: "assistant", Text: text})
	return text, t.cards, t.stats, t.calls, nil
}
