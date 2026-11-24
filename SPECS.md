# SPECS.md: Voice Sales Agent

## 1. Summary

An **agentic voice + chat sales assistant** for online shops. Here is the merchant side:

- A merchant signs up in the Next.js dashboard and enters their shop URL (or connects their Shopify-style store).
- The **Go scraper** learns the catalogue: products, prices, variants and descriptions.
- The **recommender** embeds the catalogue into pgvector.
- The merchant then pastes one `<script>` tag.

Here is what shoppers get:

- A **React widget** that talks to them by voice or text.
- The **conversation service** runs an LLM agent loop with tools: it searches the catalogue, makes live recommendations, adds items to the cart and starts checkout.
- Analytics show turns, recommendations shown and conversion.

**Demo story:**
1. Onboard "Demo Outdoor Shop".
2. The scraper finds 40 products.
3. A shopper says, "I need a light tent for two people under ¥30,000."
4. The agent recommends 3 options with cards, and adds one to the cart on request.
5. Checkout starts.
6. The dashboard funnel shows the conversion.

## 2. Requirement coverage matrix

| Requirement | Covered by | Proof |
|---|---|---|
| Own a key domain (integrations, data pipeline, conversational AI engine, client app layer) | scraper + Shopify import (integrations/data pipeline), conversation (AI engine), widget/dashboard (client) | Screenshots + traces |
| End-to-end full stack: UI → services → storage | Widget → Rails BFF → Go → Postgres/Redis | Trace screenshot |
| Scalable backend in Go + working knowledge of Rails | Go services + Rails BFF | Tests |
| React (TS) modern web apps; global state management | Widget (Zustand), dashboard (Jotai) | Code + tests |
| Distributed systems / microservices | 3 Go services + BFF, service tokens, timeouts | Architecture |
| Database optimisation + query tuning | pgvector HNSW, composite indexes, `docs/db-performance.md`, Redis cache | Doc |
| CI/CD + automated testing | GitHub Actions | CI |
| Monitoring, logging, performance | OTel traces, Prometheus, JSON logs | Jaeger/X-Ray |
| Security: authn, authz, data protection | JWT, merchant scoping, encrypted secrets, CORS allow-list | RSpec |
| Shipping features that move business metrics | Conversion funnel analytics | Dashboard screenshot |
| Preferred: SSR meta-framework, Jotai/Zustand, observability, AI-assisted dev | Next.js, both libs, OTel, `docs/AI_USAGE.md` | — |
| Voice + chat hybrid, recommendations, Shopify integration, scraping engine (product) | F2–F5 | Screenshots |

## 3. Architecture

```mermaid
flowchart LR
  shop[Merchant site + widget.js] --> widget[React widget<br/>Zustand, Web Speech]
  dash[Next.js dashboard<br/>SSR, Jotai] --> bff
  widget -->|REST + SSE| bff[Rails 8 BFF]
  bff --> conv[Go conversation<br/>agent loop]
  bff --> rec[Go recommender]
  bff --> scr[Go scraper]
  conv -->|tools| rec
  conv --> llm{{Bedrock Claude / mock}}
  conv --> polly{{Polly TTS}}
  rec --> pg[(Postgres + pgvector)]
  scr --> pg
  scr --> demo[demo-shop site]
  scr --> shopify[mock Shopify GraphQL]
  bff & conv & rec --> redis[(Redis)]
  bff --> pg
```

## 4. Repository layout

```
services/scraper/  services/recommender/  services/conversation/   (Go)
bff/                Rails 8 API app
web/widget/         React + Vite library (outputs widget.js)
web/dashboard/      Next.js app
mocks/demo-shop/    static shop site (40 products, JSON-LD)
mocks/shopify/      mock Shopify Admin GraphQL server (Go or Node)
infra/              Terraform
observability/      otel-collector.yaml, prometheus.yml
docs/
```

## 5. Features (end-to-end)

### F1: Merchant onboarding (Next.js + Rails)
- Sign up / log in (JWT in an HttpOnly cookie, set by Rails). The onboarding wizard has three steps: shop URL or "Connect Shopify (mock)", widget persona (name, tone, language EN/JA), and an allowed-origins list.
- Rails creates the merchant and calls `scraper POST /jobs`. The dashboard shows crawl progress (SSR page + client polling).
- **Accept:** the crawl reaches "40 products indexed".

### F2: Scraping engine and Shopify import (Go)
- colly crawls the demo shop with depth and rate limits, extracts JSON-LD `Product` data (with an HTML fallback selector set), normalises it and upserts it into `products`. It then calls `recommender POST /index` to embed it.
- The Shopify path uses a GraphQL `products(first:50)` query with pagination, plus a webhook `products/update` that re-indexes one product.
- **Accept:** both paths produce products, and the webhook updates a price.

### F3: Recommendations (Go + pgvector)
- `POST /recommend {merchant_id, query, filters{max_price, category}, k}` embeds the query, runs an HNSW cosine search with filters, re-ranks with rules (in stock, margin boost), and caches the result in Redis for 5 minutes.
- **Accept:** "light tent for two" returns tents first, and a repeated call is a cache hit (logged).

### F4: Conversation engine (agentic)
- `POST /conversations` starts a session. `POST /conversations/:id/messages` runs the agent loop: system prompt (persona + policies), up to 4 tool iterations, final answer plus structured `cards[]`. The response streams as SSE tokens.
- The session state (cart, history) lives in Redis with a 24 h TTL.
- **Accept (mock LLM):** the scripted dialogue triggers `search_products` → `recommend` → `add_to_cart` → `start_checkout` in order.

### F5: Widget (React, voice + chat)
- One `<script src=…/widget.js data-key=…>`. It opens a Shadow-DOM panel with a mic button (Web Speech API), a text box, streaming bubbles, product cards with "Add to cart", and a cart drawer.
- TTS uses `speechSynthesis` locally and Polly audio in the cloud (`/tts` returns an MP3 URL).
- **Accept:** Playwright drives text mode end to end. Voice is shown in a screenshot with a fake-mic flag or a documented manual check.

### F6: Conversation analytics (dashboard)
- Funnel: conversations → with recommendation → add-to-cart → checkout started. Plus top queries, average turns and a transcript viewer.
- Server-rendered with Next.js (`fetch` to Rails), with Jotai for filter state.
- **Accept:** after the e2e test the funnel shows 1/1/1/1 for today.

### F7: Observability
- One trace spans widget request → Rails → conversation → recommender → Postgres. There are Prometheus metrics for agent tool calls, LLM latency and cache hit ratio.
- **Accept:** a Jaeger (local) or X-Ray (cloud) screenshot of a single trace across 3+ services.

## 6. Data model

- `merchants(id, name, shop_url, persona jsonb, allowed_origins text[], widget_key, enc_shopify_token)`
- `users(id, merchant_id, email, password_digest)`
- `products(id, merchant_id, external_id, title, description, price_minor, currency, category, in_stock, url, image_url, embedding vector(1024))` with an HNSW index on embedding and a composite index on `(merchant_id, in_stock)`
- `conversations(id, merchant_id, started_at, turns, recommended, added_to_cart, checkout_started)`
- `messages(id, conversation_id, role, content, tool_calls jsonb, at)`

## 7. Interfaces

**Rails BFF:**
- `POST /api/auth/signup`, `POST /api/auth/login`
- `GET/PATCH /api/merchant`
- `POST /api/merchant/crawl`
- `GET /api/merchant/products`
- `GET /api/analytics/funnel?from&to`
- `GET /api/conversations/:id`

**Widget-facing:**
- `POST /w/:key/conversations`
- `POST /w/:key/conversations/:id/messages` (SSE)
- `GET /w/:key/cart/:id`
- `POST /w/:key/tts`

The Go services are internal: `/jobs`, `/index`, `/recommend`, `/conversations/*`, `/healthz`, `/metrics`.

## 8. Test plan

| Layer | Test |
|---|---|
| Go | Recommender rule re-rank; mock-LLM agent loop calls tools in order; scraper extracts JSON-LD from a fixture |
| RSpec | Signup/login; merchant A can't read merchant B's analytics; BFF crawl endpoint calls the scraper (WebMock) |
| Vitest | Widget store add-to-cart; product card render |
| Playwright | The demo story in text mode, then the dashboard funnel |

## 9. Phase 1: Local

`docker compose` runs postgres (pgvector image), redis, jaeger, otel-collector, prometheus, scraper, recommender, conversation, bff, dashboard, demo-shop (which embeds the widget) and mock-shopify. `LLM_PROVIDER=mock` and `TTS_PROVIDER=browser`.

- [ ] `tests/`: go, rspec, vitest, Playwright reports
- [ ] `screenshots/01-onboarding.png`, `02-crawl-progress.png`, `03-products.png`, `04-widget-recommendations.png`, `05-widget-cart.png`, `06-funnel.png`, `07-transcript.png`, `08-jaeger-trace.png`
- [ ] `logs/agent-tool-calls.log`, `logs/cache-hits.log`, `docs/db-performance.md` with real EXPLAIN output

## 10. Phase 2: AWS

| Local | AWS |
|---|---|
| mock LLM | Bedrock Converse (Claude model available in ap-southeast-2, or an APAC cross-region inference profile), Titan Embeddings v2 |
| browser TTS | Polly neural voice |
| compose Postgres | RDS PostgreSQL with `CREATE EXTENSION vector` |
| compose Redis | ElastiCache `cache.t4g.micro` |
| containers | ECS Fargate services behind an ALB (paths `/api`, `/w`, `/dashboard`, `/shop`); Cloud Map for internal Go services |
| Jaeger | ADOT sidecar → X-Ray |
| widget file | S3 + CloudFront (`/widget.js`) |

`scripts/deploy.sh`:
1. `terraform apply`.
2. Push images.
3. `rails db:migrate` through a one-off task.
4. Onboard the demo shop.
5. Run Playwright against the ALB with `LLM_PROVIDER=bedrock` (cap at 5 conversations).

- [ ] `screenshots/01-cloud-widget-bedrock.png`, `02-cloud-funnel.png`, `03-xray-trace.png` (X-Ray trace summary rendered from the CLI JSON or a CloudWatch widget image)
- [ ] `logs/bedrock-converse-sample.json` (no secrets), `logs/polly-sample.txt`, `resources.txt`
- [ ] `tests/playwright-cloud/`

## 11. Phase 3: Destroy

`terraform destroy`.

`verify-destroyed.sh` checks for no ECS cluster, ALB, RDS instance, ElastiCache cluster, CloudFront distribution or S3 buckets.

## 12. Out of scope

Telephony, a real Shopify app review, payments, multi-language voice tuning, and fine-tuning.
