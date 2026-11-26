# Voice Sales Agent

[![ci](https://github.com/mini4141/voice-sales-agent/actions/workflows/ci.yml/badge.svg)](https://github.com/mini4141/voice-sales-agent/actions/workflows/ci.yml)

An **agentic voice + chat sales assistant** for online shops. A merchant pastes their shop URL (or connects a Shopify-style
store); a Go scraper learns the catalogue, a recommender embeds it into pgvector, and an embeddable React widget talks to
shoppers by voice or chat, recommends products, adds them to the cart and starts checkout. A Next.js dashboard shows the
conversion funnel. Go microservices sit behind a Rails BFF on Postgres + Redis, with OpenTelemetry tracing end to end.

- Write-up (problem, architecture, stack table, screenshots, cost): [docs/PORTFOLIO.md](docs/PORTFOLIO.md)
- Proof index (screenshots, logs, test reports for local, AWS and destroy): [proof/README.md](proof/README.md)
- Engineering decisions: [docs/DECISIONS.md](docs/DECISIONS.md) · DB tuning with real `EXPLAIN ANALYZE`: [docs/db-performance.md](docs/db-performance.md) · AI usage: [docs/AI_USAGE.md](docs/AI_USAGE.md)

## Architecture

```mermaid
flowchart LR
  shop[Merchant site + widget.js] --> widget[React widget<br/>Zustand, Web Speech]
  dash[Next.js dashboard<br/>SSR, Jotai] --> bff
  widget -->|REST + SSE| bff[Rails 8 BFF<br/>JWT, CORS allow-list, rate limit]
  bff --> conv[Go conversation<br/>agent loop + tools]
  bff --> rec[Go recommender]
  bff --> scr[Go scraper<br/>colly + Shopify GraphQL]
  conv -->|tools| rec
  conv --> llm{{Bedrock Claude / mock LLM}}
  conv --> polly{{Polly TTS / browser TTS}}
  rec --> pg[(Postgres 17 + pgvector)]
  scr --> pg
  scr --> demo[demo-shop site]
  scr --> shopify[mock Shopify GraphQL]
  shopify -. products/update webhook .-> bff
  bff & conv & rec & scr --> redis[(Redis)]
  bff --> pg
  bff & conv & rec & scr -. OTLP traces .-> otel[OTel collector] --> jaeger[Jaeger / X-Ray]
```

| Path | What |
|---|---|
| `services/{scraper,recommender,conversation}` | Go microservices (one module, shared `internal/platform`) |
| `bff/` | Rails 8 API-only BFF: auth, merchants, widget config, aggregation, SSE proxy |
| `web/widget` | React 19 + TypeScript widget (Vite library mode, Shadow DOM, Zustand) → `widget.js` |
| `web/dashboard` | Next.js 15 App Router dashboard (SSR, Jotai) |
| `mocks/demo-shop`, `mocks/shopify` | static shop with JSON-LD products; mock Shopify Admin GraphQL + webhooks |
| `infra/` | Terraform (ECS Fargate, ALB, RDS pgvector, ElastiCache, S3 + CloudFront, ECR, Cloud Map, ADOT → X-Ray) |
| `e2e/` | Playwright: the demo story end to end |
| `scripts/` | `dev-up`, `dev-down`, `seed`, `test-all`, `capture-proof`, `deploy`, `destroy`, `verify-destroyed` |

## Quickstart (local, no AWS calls)

Prerequisites: Docker Desktop, Node 24 + pnpm, Go (for unit tests). Ruby is not needed on the host: Rails runs in Docker.

```bash
scripts/dev-up.sh          # builds and starts everything, then seeds the demo shop (40 products indexed)
scripts/test-all.sh        # Go, RSpec, Vitest, typecheck, Playwright e2e, Shopify smoke
scripts/capture-proof.sh phase1-local
scripts/dev-down.sh        # add -v to drop the database volume
```

| URL | |
|---|---|
| http://localhost:3100 | merchant dashboard (sign up → onboarding wizard → analytics) |
| http://localhost:8088/?vsa_key=KEY | demo shop with the widget (KEY is printed by the seed and shown in the dashboard) |
| http://localhost:3101/healthz | Rails BFF |
| http://localhost:16686 | Jaeger (traces) · http://localhost:9090 Prometheus |

Local runs use `LLM_PROVIDER=mock` (deterministic scripted agent), hash-based embeddings and browser `speechSynthesis`, so tests are reproducible and offline.

## Deploy to AWS and destroy

Everything runs from this PC with the `voice-sales-agent-deployer` profile (region `ap-southeast-2`). GitHub Actions only builds and tests.

```bash
scripts/deploy.sh          # terraform apply, push images, onboard the demo shop, run the cloud Playwright test
scripts/capture-proof.sh phase2-cloud
scripts/destroy.sh         # idempotent: scales ECS to 0, empties S3/ECR, terraform destroy
scripts/verify-destroyed.sh
```

The stack is intentionally short-lived (target under 2 hours); see [docs/PORTFOLIO.md](docs/PORTFOLIO.md) for cost and reproduction notes.
