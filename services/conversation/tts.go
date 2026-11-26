package main

import (
	"context"
	"encoding/base64"
	"io"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/polly"
	"github.com/aws/aws-sdk-go-v2/service/polly/types"
)

// TTS synthesises speech. The "browser" provider returns nothing: the widget uses speechSynthesis.
type TTS interface {
	Name() string
	// Synthesize returns an audio/mpeg data URL ("" for the browser provider).
	Synthesize(ctx context.Context, text, lang string) (string, error)
}

type browserTTS struct{}

func (browserTTS) Name() string                                   { return "browser" }
func (browserTTS) Synthesize(context.Context, string, string) (string, error) { return "", nil }

type pollyTTS struct{ c *polly.Client }

func newPolly(ctx context.Context, region string) (*pollyTTS, error) {
	cfg, err := config.LoadDefaultConfig(ctx, config.WithRegion(region))
	if err != nil {
		return nil, err
	}
	return &pollyTTS{c: polly.NewFromConfig(cfg)}, nil
}

func (*pollyTTS) Name() string { return "polly" }

func (p *pollyTTS) Synthesize(ctx context.Context, text, lang string) (string, error) {
	voice, code := types.VoiceIdJoanna, types.LanguageCodeEnUs
	if lang == "ja" {
		voice, code = types.VoiceIdTakumi, types.LanguageCodeJaJp
	}
	if len(text) > 1500 {
		text = text[:1500]
	}
	out, err := p.c.SynthesizeSpeech(ctx, &polly.SynthesizeSpeechInput{Text: aws.String(text), VoiceId: voice, LanguageCode: code,
		Engine: types.EngineNeural, OutputFormat: types.OutputFormatMp3})
	if err != nil {
		return "", err
	}
	defer out.AudioStream.Close()
	b, err := io.ReadAll(out.AudioStream)
	if err != nil {
		return "", err
	}
	return "data:audio/mpeg;base64," + base64.StdEncoding.EncodeToString(b), nil
}
