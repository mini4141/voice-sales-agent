package main

import (
	"context"
	"fmt"
	"time"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promauto"
)

// Message is one entry of the conversation history.
// Roles: "user", "assistant" (text and/or tool calls) and "tool" (a tool result).
type Message struct {
	Role       string     `json:"role"`
	Text       string     `json:"text,omitempty"`
	ToolCalls  []ToolCall `json:"tool_calls,omitempty"`
	ToolCallID string     `json:"tool_call_id,omitempty"`
	ToolName   string     `json:"tool_name,omitempty"`
}

// ToolCall is a model request to run a tool.
type ToolCall struct {
	ID   string         `json:"id"`
	Name string         `json:"name"`
	Args map[string]any `json:"args"`
}

// ToolDef describes a tool to the model (JSON-schema input).
type ToolDef struct {
	Name        string
	Description string
	Schema      map[string]any
}

// Result is either final text or a set of tool calls.
type Result struct {
	Text      string
	ToolCalls []ToolCall
}

// LLM is the provider interface: Generate(ctx, messages, tools) -> (text | tool_calls).
type LLM interface {
	Generate(ctx context.Context, system string, msgs []Message, tools []ToolDef) (Result, error)
	Name() string
}

var llmLatency = promauto.NewHistogramVec(prometheus.HistogramOpts{Name: "llm_latency_seconds", Help: "LLM Generate latency",
	Buckets: []float64{.005, .01, .05, .1, .25, .5, 1, 2, 5, 10, 30}}, []string{"provider"})

// timed wraps Generate with latency metrics.
func timed(ctx context.Context, l LLM, system string, msgs []Message, tools []ToolDef) (Result, error) {
	start := time.Now()
	res, err := l.Generate(ctx, system, msgs, tools)
	llmLatency.WithLabelValues(l.Name()).Observe(time.Since(start).Seconds())
	return res, err
}

func yen(minor int64, cur string) string {
	s := fmt.Sprint(minor)
	for i := len(s) - 3; i > 0; i -= 3 {
		s = s[:i] + "," + s[i:]
	}
	if cur == "JPY" || cur == "" {
		return "¥" + s
	}
	return cur + " " + s
}
