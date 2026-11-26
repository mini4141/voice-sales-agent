# Voice Sales Agent: an agentic voice + chat shop assistant

> Technical write-up of a full-stack, AI-product portfolio project: Go microservices behind a Rails BFF, a React/TypeScript
> embeddable widget, a Next.js dashboard, Postgres + pgvector, Redis, OpenTelemetry, and an AWS deployment described entirely in Terraform.
> Repo: <https://github.com/mini4141/voice-sales-agent> · Proof index: [proof/README.md](../proof/README.md)

## The problem

Small online shops lose sales because shoppers cannot find the right product and nobody is there to answer. A chatbot that only answers
questions does not move revenue; the assistant has to **recommend, add to cart and start checkout**, and the merchant has to **see the
conversion impact**. It also has to onboard in minutes: paste a shop URL (or connect Shopify), no catalogue upload.

## What it does

1. A merchant signs up in the Next.js dashboard, enters a shop URL (or "Connect Shopify (mock)"), picks a persona and an allowed-origins list.
2. The **Go scraper** crawls the shop (colly, depth/rate limited, `robots.txt` respected), extracts JSON-LD `Product` data (with an HTML-selector fallback) or pages through a Shopify GraphQL `products(first:N)` query, and upserts products. A `products/update` webhook re-indexes one product.
3. The **Go recommender** embeds products into **pgvector** (HNSW, cosine), serves filtered similarity search, re-ranks with business rules (in stock, margin boost) and caches results in Redis for 5 minutes.
4. The merchant pastes one `<script>` tag. The **React widget** (Shadow DOM, Zustand) opens a panel with chat, a mic button (Web Speech API), streamed answers, product cards and a cart drawer.
5. The **Go conversation service** runs the agent loop: system prompt (persona + policies), up to 4 tool iterations over `search_products`, `get_product`, `recommend`, `add_to_cart`, `get_cart`, `start_checkout`, session and cart in Redis, answer streamed as SSE.
6. The dashboard shows the **conversion funnel** (conversations → recommendation → add-to-cart → checkout), top queries, average turns and a transcript viewer that lists the tool chain.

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
  shopify -. webhook .-> bff
  bff & conv & rec & scr --> redis[(Redis)]
  bff --> pg
  bff & conv & rec & scr -. OTLP .-> otel[OTel / ADOT collector] --> xray[Jaeger locally / X-Ray in AWS]
```

AWS layout (`infra/`, Terraform): ALB (`/api`, `/w`, `/dashboard`, `/shop`) → ECS Fargate services (bff, dashboard, demo-shop, plus internal scraper,
recommender, conversation, mock-shopify, ADOT collector found through Cloud Map `*.vsa.local`) → RDS PostgreSQL 17 (pgvector) and ElastiCache Redis,
widget served from S3 + CloudFront, images in ECR. No NAT gateway; databases are private and admit only the app security group.

## Stack → requirement

| Requirement | Where it is in this repo | Proof |
|---|---|---|
| Own a key domain (integrations, data pipeline, conversational AI engine, client layer) | `services/scraper` (colly crawl, Shopify GraphQL + webhook), `services/conversation` (agent loop, tools, SSE), `web/widget`, `web/dashboard` | screenshots 01–07, [shopify-smoke.log](../proof/phase1-local/logs/shopify-smoke.log) |
| End-to-end full stack: UI → services → storage | widget → Rails BFF → Go → Postgres/Redis | [Jaeger trace](../proof/phase1-local/screenshots/08-jaeger-trace.png), [X-Ray trace](../proof/phase2-cloud/screenshots/03-xray-trace.png) |
| Scalable backend in Go + Rails working knowledge | three Go services (`services/`), Rails 8 API-only BFF (`bff/`) | [go-test.log](../proof/phase1-local/tests/go-test.log), [rspec.log](../proof/phase1-local/tests/rspec.log) |
| React + TypeScript, global state | widget (React 19, Vite library mode, **Zustand**), dashboard (Next.js 15 App Router, **Jotai**) | [vitest.log](../proof/phase1-local/tests/vitest.log) |
| Distributed systems / microservices | BFF fan-out, shared service token, hard timeouts, Cloud Map discovery, per-service health + metrics | architecture above |
| Database optimisation / query tuning | HNSW index, composite `(merchant_id, started_at)` index, Redis cache | [db-performance.md](db-performance.md) |
| CI/CD + automated testing | GitHub Actions: Go, RSpec (pgvector service), Vitest + builds, full-stack Playwright | [ci.yml](../.github/workflows/ci.yml) |
| Monitoring, logging, performance | OpenTelemetry (W3C trace context Rails → Go → Postgres), Prometheus metrics, JSON logs; Jaeger locally, X-Ray via ADOT | [Prometheus](../proof/phase1-local/screenshots/12-prometheus-agent-tools.png), [logs](../proof/phase1-local/logs/) |
| Security: authn, authz, data protection | JWT in an HttpOnly cookie, merchant-scoped queries, Rails `encrypts` for the Shopify token, per-widget-key CORS allow-list, Rack::Attack rate limits (Redis), HMAC-verified webhooks, service token between tiers | [RSpec](../proof/phase1-local/tests/rspec.log) |
| Features that move business metrics | conversion funnel, top queries, transcript viewer | [funnel](../proof/phase1-local/screenshots/06-funnel.png) |
| SSR meta-framework, Jotai/Zustand, observability, AI-assisted dev | Next.js SSR pages, both state libraries, OTel, [AI_USAGE.md](AI_USAGE.md) | |
| Voice + chat hybrid, recommendations, Shopify, scraping engine | widget mic + Polly/browser TTS, recommender, mock Shopify, colly | [voice screenshot](../proof/phase1-local/screenshots/09-widget-voice-listening.png) |

## Screenshots

| | |
|---|---|
| ![widget recommendations](../proof/phase1-local/screenshots/04-widget-recommendations.png) | ![funnel](../proof/phase1-local/screenshots/06-funnel.png) |
| Widget: "light tent for two people under ¥30,000" → three ranked tents | Dashboard funnel 1 / 1 / 1 / 1 after the e2e run |
| ![jaeger](../proof/phase1-local/screenshots/08-jaeger-trace.png) | ![onboarding](../proof/phase1-local/screenshots/02-crawl-progress.png) |
| One trace across bff → conversation → recommender → Postgres | Crawl finished: "40 products indexed" |

Cloud run: see [proof/phase2-cloud](../proof/phase2-cloud/) (widget on the ALB, funnel, X-Ray trace rendered from `aws xray batch-get-traces`, CloudWatch CPU graph, resource list).

## What was hard

- **No Ruby on the host.** The PC is Windows with Docker Desktop, so Rails runs only in containers (generated, tested and shipped from `ruby:3.4`), and every script is POSIX bash that works from Git Bash.
- **pgvector planner behaviour.** The HNSW index was ignored until stats and visibility info were fresh (`VACUUM ANALYZE`) and the query vector was a constant; `scripts/db-perf.sh` encodes the working recipe and records the real plans (vector search 87 ms → 5 ms, funnel 13 ms → 1.2 ms).
- **Streaming through a BFF.** The agent answer is SSE from Go; Rails proxies it with `ActionController::Live` while keeping CORS, rate limiting, tenant checks and trace propagation intact.
- **Tracing across Ruby and Go with X-Ray.** X-Ray only accepts trace ids that start with a timestamp; the BFF is always the trace root, so it generates X-Ray-compatible ids and the Go services inherit them via `traceparent`.
- **Deterministic agent tests.** The LLM is an interface (`Generate(ctx, messages, tools)`); a scripted mock drives `search_products → recommend → add_to_cart → start_checkout` in tests and CI, while a Bedrock Converse implementation (tool use) is used in the cloud when the account allows it.
- **Bedrock access.** Every Bedrock call (Claude, Nova, Titan) returned `Operation not allowed` for the deployer account, so the cloud showcase runs the mock LLM and hash embeddings; the failure is recorded in [bedrock-converse-sample.json](../proof/phase2-cloud/logs/bedrock-converse-sample.json). Polly neural TTS and X-Ray are real.
- **Cost discipline.** No NAT gateway (tasks use public IPs, databases stay private), smallest instance sizes, 1-day log retention, force-destroyable buckets/repos, and a destroy script plus a verification script that queries the tagging API and confirms each hit directly.

## Approximate AWS cost

The cloud stack was up for roughly 45 minutes (created about 20:20 UTC, destroyed and verified by 21:05 UTC on 2026-11-26). Estimated on-demand cost in ap-southeast-2, **about US$0.30 in total** (an estimate from list prices, not from the bill):

| Item | Approx. rate | ~45 min |
|---|---|---|
| Fargate: 7 x 0.25 vCPU / 0.5 GB + 1 x 0.5 vCPU / 1 GB | ~$0.12 / h | ~$0.09 |
| ALB | ~$0.03 / h | ~$0.02 |
| RDS `db.t4g.micro` (single-AZ, 20 GB gp3) | ~$0.02 / h | ~$0.02 |
| ElastiCache `cache.t4g.micro` | ~$0.02 / h | ~$0.02 |
| Public IPv4 addresses (8 tasks + ALB) | ~$0.005 / h each | ~$0.04 |
| Polly, X-Ray, CloudWatch Logs (1-day retention), ECR | pennies | < $0.05 |

No NAT gateway (the usual hidden cost), no Multi-AZ, no provisioned IOPS, no CloudFront (blocked on this account), Bedrock not usable on this account so there was no model spend. `scripts/verify-destroyed.sh` confirmed nothing billable was left.

## Reproduce

```bash
git clone https://github.com/mini4141/voice-sales-agent && cd voice-sales-agent
scripts/dev-up.sh && scripts/test-all.sh && scripts/capture-proof.sh phase1-local   # local, no AWS
scripts/deploy.sh && scripts/capture-proof.sh phase2-cloud                           # AWS (profile voice-sales-agent-deployer, ap-southeast-2)
scripts/destroy.sh && scripts/verify-destroyed.sh                                    # always finish with these
```
