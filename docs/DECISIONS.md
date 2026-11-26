# Decisions

One line each: date, decision, reason.

- 2026-11-27 Go services target Go 1.26 (images use `golang:1.26-alpine`), not 1.25. Reason: the current releases of colly/goquery, client_golang, go-redis and OpenTelemetry declare `go 1.26`; pinning ~30 modules back to 1.25-compatible versions adds risk for no benefit. Host toolchain is 1.27.4.
- 2026-11-27 Ruby is not installed on the host, so Rails runs only inside Docker (`ruby:3.4` images; `scripts/test-all.sh` runs RSpec in a container). Reason: native gems on Windows are fragile; container gives the same Ruby 3.4 as CI.
- 2026-11-27 Host ports are remapped (Postgres 55433, dashboard 3100, BFF 3101) via `.env`. Reason: 3000/4317/5432 are used by other local stacks.
- 2026-11-27 Prices are stored as integer `price_minor`; JPY is zero-decimal so ¥30,000 = 30000. Reason: demo shop sells in JPY.
- 2026-11-27 Rails schema is kept in migrations only (`dump_schema_after_migration=false`, run `db:migrate` explicitly); the `vector` column and HNSW index are created with raw SQL. Reason: avoids pg_dump/structure.sql version coupling.
- 2026-11-27 `/tts` returns an `audio/mpeg` data URL instead of an S3 URL. Reason: no extra bucket/IAM; the widget plays it directly.
- 2026-11-27 Widget "Add to cart" button uses an extra `POST /w/:key/cart/:id` endpoint (not in SPECS §7). Reason: button must add without an LLM round trip.
- 2026-11-27 Shopify `products/update` webhook goes mock Shopify -> Rails (HMAC verified) -> scraper. Reason: Rails is the only public edge; Go services trust only Rails.
- 2026-11-27 Crawl job state lives in Redis (scraper); BFF aggregates job state + product list from Go services. Reason: demonstrates BFF fan-out without a jobs table.
