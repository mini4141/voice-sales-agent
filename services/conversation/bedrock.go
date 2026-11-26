package main

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/bedrockruntime"
	"github.com/aws/aws-sdk-go-v2/service/bedrockruntime/document"
	"github.com/aws/aws-sdk-go-v2/service/bedrockruntime/types"
)

// bedrockLLM talks to an Anthropic Claude model through the Bedrock Converse API with tool use.
type bedrockLLM struct {
	c     *bedrockruntime.Client
	model string
}

func newBedrock(ctx context.Context, region, model string) (*bedrockLLM, error) {
	if model == "" {
		return nil, errors.New("BEDROCK_MODEL_ID is required when LLM_PROVIDER=bedrock")
	}
	cfg, err := config.LoadDefaultConfig(ctx, config.WithRegion(region))
	if err != nil {
		return nil, err
	}
	return &bedrockLLM{c: bedrockruntime.NewFromConfig(cfg), model: model}, nil
}

func (*bedrockLLM) Name() string { return "bedrock" }

// toConverse maps our history to Converse messages. Consecutive tool results are merged into
// one user message (toolResult blocks), and consecutive same-role messages are merged.
func toConverse(msgs []Message) []types.Message {
	var out []types.Message
	push := func(role types.ConversationRole, blocks ...types.ContentBlock) {
		if n := len(out); n > 0 && out[n-1].Role == role {
			out[n-1].Content = append(out[n-1].Content, blocks...)
			return
		}
		out = append(out, types.Message{Role: role, Content: blocks})
	}
	for _, m := range msgs {
		switch m.Role {
		case "user":
			push(types.ConversationRoleUser, &types.ContentBlockMemberText{Value: m.Text})
		case "assistant":
			var blocks []types.ContentBlock
			if m.Text != "" {
				blocks = append(blocks, &types.ContentBlockMemberText{Value: m.Text})
			}
			for _, tc := range m.ToolCalls {
				blocks = append(blocks, &types.ContentBlockMemberToolUse{Value: types.ToolUseBlock{
					ToolUseId: aws.String(tc.ID), Name: aws.String(tc.Name), Input: document.NewLazyDocument(tc.Args)}})
			}
			if len(blocks) > 0 {
				push(types.ConversationRoleAssistant, blocks...)
			}
		case "tool":
			var v any
			if json.Unmarshal([]byte(m.Text), &v) != nil {
				v = map[string]any{"text": m.Text}
			}
			if _, isMap := v.(map[string]any); !isMap {
				v = map[string]any{"result": v}
			}
			push(types.ConversationRoleUser, &types.ContentBlockMemberToolResult{Value: types.ToolResultBlock{
				ToolUseId: aws.String(m.ToolCallID),
				Content:   []types.ToolResultContentBlock{&types.ToolResultContentBlockMemberJson{Value: document.NewLazyDocument(v)}}}})
		}
	}
	return out
}

func (b *bedrockLLM) Generate(ctx context.Context, system string, msgs []Message, tools []ToolDef) (Result, error) {
	in := &bedrockruntime.ConverseInput{
		ModelId:         aws.String(b.model),
		System:          []types.SystemContentBlock{&types.SystemContentBlockMemberText{Value: system}},
		Messages:        toConverse(msgs),
		InferenceConfig: &types.InferenceConfiguration{MaxTokens: aws.Int32(700), Temperature: aws.Float32(0.3)},
	}
	if len(tools) > 0 {
		cfg := &types.ToolConfiguration{}
		for _, t := range tools {
			cfg.Tools = append(cfg.Tools, &types.ToolMemberToolSpec{Value: types.ToolSpecification{
				Name: aws.String(t.Name), Description: aws.String(t.Description),
				InputSchema: &types.ToolInputSchemaMemberJson{Value: document.NewLazyDocument(t.Schema)}}})
		}
		in.ToolConfig = cfg
	}
	out, err := b.c.Converse(ctx, in)
	if err != nil {
		return Result{}, err
	}
	msg, ok := out.Output.(*types.ConverseOutputMemberMessage)
	if !ok {
		return Result{}, errors.New("unexpected converse output")
	}
	var res Result
	for _, blk := range msg.Value.Content {
		switch v := blk.(type) {
		case *types.ContentBlockMemberText:
			res.Text += v.Value
		case *types.ContentBlockMemberToolUse:
			args := map[string]any{}
			if v.Value.Input != nil {
				_ = v.Value.Input.UnmarshalSmithyDocument(&args)
			}
			res.ToolCalls = append(res.ToolCalls, ToolCall{ID: aws.ToString(v.Value.ToolUseId), Name: aws.ToString(v.Value.Name), Args: args})
		}
	}
	return res, nil
}
