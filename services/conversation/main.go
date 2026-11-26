// Conversation: the agent loop (LLM + tool use), Redis sessions, SSE streaming and TTS.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"

	"github.com/mini4141/voice-sales-agent/services/internal/platform"
)

type server struct {
	db    *pgxpool.Pool
	rdb   *redis.Client
	agent *Agent
	tts   TTS
}

const sessionTTL = 24 * time.Hour

func (s *server) load(ctx context.Context, id string) (*Session, error) {
	raw, err := s.rdb.Get(ctx, "sess:"+id).Bytes()
	if err != nil {
		return nil, err
	}
	var sess Session
	return &sess, json.Unmarshal(raw, &sess)
}

func (s *server) save(ctx context.Context, sess *Session) {
	b, _ := json.Marshal(sess)
	s.rdb.Set(ctx, "sess:"+sess.ID, b, sessionTTL)
}

func (s *server) start(w http.ResponseWriter, r *http.Request) {
	var req struct {
		MerchantID int64   `json:"merchant_id"`
		Persona    Persona `json:"persona"`
	}
	if platform.Decode(r, &req) != nil || req.MerchantID == 0 {
		platform.JSON(w, 400, map[string]string{"error": "merchant_id required"})
		return
	}
	id := uuid.NewString()
	if _, err := s.db.Exec(r.Context(), `INSERT INTO conversations (id, merchant_id) VALUES ($1,$2)`, id, req.MerchantID); err != nil {
		platform.JSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	sess := &Session{ID: id, MerchantID: req.MerchantID, Persona: req.Persona}
	s.save(r.Context(), sess)
	platform.JSON(w, 201, map[string]string{"id": id})
}

func sse(w http.ResponseWriter, event string, data any) {
	b, _ := json.Marshal(data)
	fmt.Fprintf(w, "event: %s\ndata: %s\n\n", event, b)
	if f, ok := w.(http.Flusher); ok {
		f.Flush()
	}
}

func cartView(sess *Session) map[string]any {
	total, n := sess.cartTotal()
	return map[string]any{"items": sess.Cart, "count": n, "total_minor": total}
}

func (s *server) message(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	id := r.PathValue("id")
	var req struct {
		Text string `json:"text"`
	}
	if platform.Decode(r, &req) != nil || strings.TrimSpace(req.Text) == "" {
		platform.JSON(w, 400, map[string]string{"error": "text required"})
		return
	}
	sess, err := s.load(ctx, id)
	if err != nil {
		platform.JSON(w, 404, map[string]string{"error": "conversation not found or expired"})
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("X-Accel-Buffering", "no")
	w.WriteHeader(200)

	text, cards, stats, calls, err := s.agent.Run(ctx, sess, req.Text)
	if err != nil {
		slog.ErrorContext(ctx, "agent", "err", err)
		sse(w, "error", map[string]string{"error": "assistant unavailable"})
		return
	}
	for _, c := range calls {
		sse(w, "tool", map[string]any{"name": c.Name})
	}
	for _, word := range strings.SplitAfter(text, " ") { // stream the answer as token events
		sse(w, "token", map[string]string{"text": word})
		time.Sleep(12 * time.Millisecond)
	}
	if len(cards) > 0 {
		sse(w, "cards", map[string]any{"cards": cards})
	}
	sse(w, "cart", cartView(sess))
	s.save(ctx, sess)
	s.persist(ctx, sess, req.Text, text, calls, stats)
	sse(w, "done", map[string]any{"conversation_id": id})
}

// persist stores the transcript and the funnel counters.
func (s *server) persist(ctx context.Context, sess *Session, user, reply string, calls []ToolCall, st Stats) {
	callsJSON, _ := json.Marshal(calls)
	_, err := s.db.Exec(ctx, `WITH m AS (
		INSERT INTO messages (conversation_id, role, content) VALUES ($1,'user',$2)
	), a AS (
		INSERT INTO messages (conversation_id, role, content, tool_calls) VALUES ($1,'assistant',$3,$4::jsonb)
	) UPDATE conversations SET turns = turns + 1, recommendations_shown = recommendations_shown + $5,
	    add_to_cart = add_to_cart + $6, checkout_started = GREATEST(checkout_started, $7),
	    first_query = COALESCE(first_query, $2) WHERE id = $1`,
		sess.ID, user, reply, string(callsJSON), st.Recommended, st.AddToCart, st.Checkout)
	if err != nil {
		slog.ErrorContext(ctx, "persist", "err", err)
	}
}

func (s *server) cart(w http.ResponseWriter, r *http.Request) {
	sess, err := s.load(r.Context(), r.PathValue("id"))
	if err != nil {
		platform.JSON(w, 404, map[string]string{"error": "conversation not found or expired"})
		return
	}
	platform.JSON(w, 200, cartView(sess))
}

// addItem is the widget "Add to cart" button: same cart, no LLM round trip.
func (s *server) addItem(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	var req struct {
		ProductID int64 `json:"product_id"`
		Qty       int   `json:"qty"`
	}
	sess, err := s.load(ctx, r.PathValue("id"))
	if err != nil || platform.Decode(r, &req) != nil || req.ProductID == 0 {
		platform.JSON(w, 404, map[string]string{"error": "conversation or product not found"})
		return
	}
	t := &turn{a: s.agent, s: sess}
	p, err := t.fetch(ctx, req.ProductID)
	if err != nil {
		platform.JSON(w, 404, map[string]string{"error": "product not found"})
		return
	}
	sess.addToCart(p, req.Qty)
	toolCalls.WithLabelValues("add_to_cart_button").Inc()
	s.save(ctx, sess)
	_, _ = s.db.Exec(ctx, `UPDATE conversations SET add_to_cart = add_to_cart + 1 WHERE id = $1`, sess.ID)
	platform.JSON(w, 200, cartView(sess))
}

func (s *server) speak(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Text     string `json:"text"`
		Language string `json:"language"`
	}
	if platform.Decode(r, &req) != nil || req.Text == "" {
		platform.JSON(w, 400, map[string]string{"error": "text required"})
		return
	}
	url, err := s.tts.Synthesize(r.Context(), req.Text, req.Language)
	if err != nil {
		platform.JSON(w, 502, map[string]string{"error": err.Error()})
		return
	}
	platform.JSON(w, 200, map[string]string{"provider": s.tts.Name(), "audio_url": url})
}

func main() {
	platform.NewLogger("conversation")
	ctx := context.Background()
	defer platform.InitTracing(ctx, "conversation")(ctx)
	db, err := platform.NewPool(ctx)
	if err != nil {
		slog.Error("db", "err", err)
		os.Exit(1)
	}
	region := platform.Env("AWS_REGION", "ap-southeast-2")
	var llm LLM = mockLLM{}
	if platform.Env("LLM_PROVIDER", "mock") == "bedrock" {
		b, err := newBedrock(ctx, region, platform.Env("BEDROCK_MODEL_ID", ""))
		if err != nil {
			slog.Error("bedrock", "err", err)
			os.Exit(1)
		}
		llm = b
	}
	var tts TTS = browserTTS{}
	if platform.Env("TTS_PROVIDER", "browser") == "polly" {
		p, err := newPolly(ctx, region)
		if err != nil {
			slog.Error("polly", "err", err)
			os.Exit(1)
		}
		tts = p
	}
	slog.Info("providers", "llm", llm.Name(), "tts", tts.Name())
	s := &server{db: db, rdb: platform.NewRedis(), tts: tts,
		agent: &Agent{llm: llm, recommenderURL: platform.Env("RECOMMENDER_URL", "http://recommender:8082"), shopURL: platform.Env("CHECKOUT_BASE_URL", "http://localhost:8088")}}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /conversations", s.start)
	mux.HandleFunc("POST /conversations/{id}/messages", s.message)
	mux.HandleFunc("GET /conversations/{id}/cart", s.cart)
	mux.HandleFunc("POST /conversations/{id}/cart", s.addItem)
	mux.HandleFunc("POST /tts", s.speak)
	platform.Serve("conversation", platform.Env("PORT", "8083"), mux)
}
