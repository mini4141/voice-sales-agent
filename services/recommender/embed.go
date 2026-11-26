package main

import (
	"context"
	"encoding/json"
	"hash/fnv"
	"math"
	"strings"
	"unicode"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/bedrockruntime"
)

const dims = 1024

// Embedder turns text into a 1024-d vector.
type Embedder interface {
	Embed(ctx context.Context, text string) ([]float32, error)
}

// hashEmbedder is the deterministic offline stand-in: signed feature hashing of
// normalised unigrams and bigrams, L2-normalised.
type hashEmbedder struct{}

var stop = map[string]bool{"a": true, "an": true, "the": true, "for": true, "i": true, "need": true, "want": true, "under": true,
	"below": true, "with": true, "and": true, "of": true, "to": true, "in": true, "me": true, "my": true, "some": true, "is": true,
	"it": true, "on": true, "yen": true, "looking": true, "find": true, "show": true, "please": true, "do": true, "you": true, "have": true, "any": true}

var synonyms = map[string]string{"1": "one", "2": "two", "3": "three", "4": "four", "6": "six", "people": "person", "persons": "person",
	"lightweight": "light", "ultralight": "light", "ul": "light", "2p": "two person", "1p": "one person", "3p": "three person",
	"4p": "four person", "6p": "six person", "tents": "tent", "shelter": "tent", "kg": ""}

func tokens(text string) []string {
	f := strings.FieldsFunc(strings.ToLower(text), func(r rune) bool { return !unicode.IsLetter(r) && !unicode.IsDigit(r) })
	var out []string
	for _, w := range f {
		if s, ok := synonyms[w]; ok {
			out = append(out, strings.Fields(s)...)
			continue
		}
		if stop[w] || len(w) < 2 {
			continue
		}
		if len(w) > 3 && strings.HasSuffix(w, "s") && !strings.HasSuffix(w, "ss") {
			w = w[:len(w)-1]
		}
		out = append(out, w)
	}
	return out
}

func (hashEmbedder) Embed(_ context.Context, text string) ([]float32, error) {
	v := make([]float32, dims)
	add := func(tok string, w float32) {
		h := fnv.New64a()
		h.Write([]byte(tok))
		s := h.Sum64()
		sign := float32(1)
		if s>>40&1 == 1 {
			sign = -1
		}
		v[s%dims] += sign * w
	}
	t := tokens(text)
	for i, w := range t {
		add(w, 1)
		if i > 0 {
			add(t[i-1]+"_"+w, 0.5)
		}
	}
	var n float64
	for _, x := range v {
		n += float64(x * x)
	}
	if n == 0 {
		return v, nil
	}
	n = math.Sqrt(n)
	for i := range v {
		v[i] = float32(float64(v[i]) / n)
	}
	return v, nil
}

// bedrockEmbedder calls Titan Text Embeddings v2 (1024 dims, normalised).
type bedrockEmbedder struct {
	c     *bedrockruntime.Client
	model string
}

func newBedrockEmbedder(ctx context.Context, region, model string) (*bedrockEmbedder, error) {
	cfg, err := config.LoadDefaultConfig(ctx, config.WithRegion(region))
	if err != nil {
		return nil, err
	}
	return &bedrockEmbedder{c: bedrockruntime.NewFromConfig(cfg), model: model}, nil
}

func (b *bedrockEmbedder) Embed(ctx context.Context, text string) ([]float32, error) {
	body, _ := json.Marshal(map[string]any{"inputText": text, "dimensions": dims, "normalize": true})
	out, err := b.c.InvokeModel(ctx, &bedrockruntime.InvokeModelInput{ModelId: aws.String(b.model), Body: body,
		ContentType: aws.String("application/json"), Accept: aws.String("application/json")})
	if err != nil {
		return nil, err
	}
	var r struct {
		Embedding []float32 `json:"embedding"`
	}
	if err := json.Unmarshal(out.Body, &r); err != nil {
		return nil, err
	}
	return r.Embedding, nil
}
