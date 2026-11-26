package main

import (
	"context"
	"encoding/json"
	"fmt"
	"regexp"
	"strconv"
	"strings"
)

// mockLLM is a deterministic scripted provider used by tests, CI and offline dev.
// It inspects the latest user message and the tool results gathered so far this turn.
type mockLLM struct{}

func (mockLLM) Name() string { return "mock" }

var (
	reCheckout = regexp.MustCompile(`(?i)check ?out|\bpay\b|place (the |my )?order|purchase|チェックアウト|購入`)
	reAdd      = regexp.MustCompile(`(?i)\badd\b|\btake\b|cart|カート|追加`)
	rePrice    = regexp.MustCompile(`(?i)(?:under|below|less than|within|up to|max(?:imum)?|budget(?: of)?)\s*(?:¥|￥|jpy\s*)?\s*([\d][\d,]*)|([\d][\d,]*)\s*(?:yen|円)\s*(?:以下|or less)?`)
)

func parseMaxPrice(text string) int64 {
	m := rePrice.FindStringSubmatch(text)
	if m == nil {
		return 0
	}
	s := m[1]
	if s == "" {
		s = m[2]
	}
	n, _ := strconv.ParseInt(strings.ReplaceAll(s, ",", ""), 10, 64)
	return n
}

func ordinal(text string) int {
	l := strings.ToLower(text)
	switch {
	case strings.Contains(l, "third") || strings.Contains(l, "3rd") || strings.Contains(text, "三"):
		return 2
	case strings.Contains(l, "second") || strings.Contains(l, "2nd") || strings.Contains(text, "二"):
		return 1
	}
	return 0
}

type brief struct {
	ID         int64  `json:"id"`
	Title      string `json:"title"`
	PriceMinor int64  `json:"price_minor"`
	Currency   string `json:"currency"`
}

// toolResult finds the latest result of tool name in msgs and decodes its "products" field.
func toolProducts(msgs []Message, names ...string) []brief {
	for i := len(msgs) - 1; i >= 0; i-- {
		m := msgs[i]
		if m.Role != "tool" {
			continue
		}
		for _, n := range names {
			if m.ToolName == n {
				var r struct {
					Products []brief `json:"products"`
				}
				if json.Unmarshal([]byte(m.Text), &r) == nil && len(r.Products) > 0 {
					return r.Products
				}
			}
		}
	}
	return nil
}

func lastTool(msgs []Message, name string) (string, bool) {
	for i := len(msgs) - 1; i >= 0; i-- {
		if msgs[i].Role == "tool" && msgs[i].ToolName == name {
			return msgs[i].Text, true
		}
		if msgs[i].Role == "user" {
			return "", false
		}
	}
	return "", false
}

func (mockLLM) Generate(_ context.Context, system string, msgs []Message, _ []ToolDef) (Result, error) {
	ja := strings.Contains(system, "Language: ja")
	last := -1
	for i := len(msgs) - 1; i >= 0; i-- {
		if msgs[i].Role == "user" {
			last = i
			break
		}
	}
	if last < 0 {
		return Result{Text: "Hello!"}, nil
	}
	user, tail := msgs[last].Text, msgs[last+1:]
	called := map[string]bool{}
	for _, m := range tail {
		for _, c := range m.ToolCalls {
			called[c.Name] = true
		}
	}
	call := func(name string, args map[string]any) (Result, error) {
		return Result{ToolCalls: []ToolCall{{ID: fmt.Sprintf("mock-%s-%d", name, len(msgs)), Name: name, Args: args}}}, nil
	}
	tr := func(en, jp string) string {
		if ja {
			return jp
		}
		return en
	}

	switch {
	case reCheckout.MatchString(user):
		if !called["get_cart"] {
			return call("get_cart", map[string]any{})
		}
		if !called["start_checkout"] {
			return call("start_checkout", map[string]any{})
		}
		raw, _ := lastTool(tail, "start_checkout")
		var r struct {
			URL   string `json:"checkout_url"`
			Total int64  `json:"total_minor"`
			Items int    `json:"items"`
			Error string `json:"error"`
		}
		_ = json.Unmarshal([]byte(raw), &r)
		if r.Error != "" {
			return Result{Text: tr("Your cart is empty. Tell me what you are looking for and I will find it.", "カートが空です。お探しの商品を教えてください。")}, nil
		}
		return Result{Text: fmt.Sprintf(tr("Great, starting checkout for %d item(s), total %s. Complete your order here: %s", "チェックアウトを開始しました。%d点、合計%s。こちらでご注文を完了してください: %s"), r.Items, yen(r.Total, "JPY"), r.URL)}, nil

	case reAdd.MatchString(user):
		if !called["add_to_cart"] {
			ps := toolProducts(msgs, "recommend", "search_products")
			idx := ordinal(user)
			if idx >= len(ps) {
				idx = 0
			}
			if len(ps) == 0 {
				return Result{Text: tr("I have nothing to add yet. Tell me what you need and I will recommend something.", "まだ追加できる商品がありません。ご希望を教えてください。")}, nil
			}
			return call("add_to_cart", map[string]any{"product_id": ps[idx].ID, "qty": 1})
		}
		raw, _ := lastTool(tail, "add_to_cart")
		var r struct {
			Title string `json:"title"`
			Total int64  `json:"cart_total_minor"`
			Error string `json:"error"`
		}
		_ = json.Unmarshal([]byte(raw), &r)
		if r.Error != "" {
			return Result{Text: tr("Sorry, I could not add that item.", "申し訳ありません、追加できませんでした。")}, nil
		}
		return Result{Text: fmt.Sprintf(tr("Added %s to your cart. Your cart total is %s. Shall I check out for you?", "%sをカートに追加しました。合計は%sです。チェックアウトしますか？"), r.Title, yen(r.Total, "JPY"))}, nil
	}

	// Default: search, then recommend, then summarise.
	max := parseMaxPrice(user)
	filters := map[string]any{}
	if max > 0 {
		filters["max_price"] = max
	}
	if !called["search_products"] {
		return call("search_products", map[string]any{"query": user, "filters": filters})
	}
	if !called["recommend"] {
		return call("recommend", map[string]any{"context": user, "filters": filters})
	}
	ps := toolProducts(tail, "recommend")
	if len(ps) == 0 {
		return Result{Text: tr("I could not find a matching product. Could you tell me a bit more about what you need or your budget?", "該当する商品が見つかりませんでした。ご予算やご希望をもう少し教えてください。")}, nil
	}
	var b strings.Builder
	b.WriteString(tr("Here are my top picks for you: ", "おすすめはこちらです: "))
	for i, p := range ps {
		if i > 0 {
			b.WriteString("; ")
		}
		fmt.Fprintf(&b, "%d) %s (%s)", i+1, p.Title, yen(p.PriceMinor, p.Currency))
	}
	b.WriteString(tr(". Would you like me to add one to your cart?", "。カートに追加しましょうか？"))
	return Result{Text: b.String()}, nil
}
