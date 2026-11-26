#!/usr/bin/env bash
# Usage: scripts/capture-proof.sh phase1-local | phase2-cloud
# phase1-local: screenshots (Playwright, headless), logs from the running local stack, test reports.
# phase2-cloud: delegated to scripts/capture-cloud.sh (reads the deployed endpoints from Terraform outputs).
set -euo pipefail
cd "$(dirname "$0")/.."
PHASE=${1:?usage: capture-proof.sh phase1-local|phase2-cloud}
[ -f .env ] || cp .env.example .env
set -a; . ./.env; set +a

if [ "$PHASE" = "phase2-cloud" ]; then exec bash scripts/capture-cloud.sh; fi
[ "$PHASE" = "phase1-local" ] || { echo "unknown phase $PHASE"; exit 2; }

P="proof/$PHASE"
mkdir -p "$P/screenshots" "$P/logs" "$P/tests"
curl -fs "http://localhost:${PORT_BFF:-3101}/healthz" >/dev/null || bash scripts/dev-up.sh
[ -f .local/demo-crawl.json ] || node scripts/seed.mjs

echo "== screenshots + e2e (Playwright) =="
(cd e2e && pnpm install --frozen-lockfile >/dev/null && pnpm exec playwright install chromium >/dev/null \
  && SHOTS_DIR="../$P/screenshots" PROOF_DIR="../$P" CHECK_OBSERVABILITY=1 pnpm exec playwright test) 2>&1 | tee "$P/tests/playwright.log"

echo "== Shopify smoke =="
node scripts/smoke-shopify.mjs 2>&1 | tee "$P/logs/shopify-smoke.log"

echo "== cache hits =="
node scripts/cache-demo.mjs 3 >/dev/null

echo "== service logs =="
docker compose logs --no-color conversation 2>&1 | grep '"msg":"tool_call"' | sed -E 's/^[^|]*\| //' > "$P/logs/agent-tool-calls.log" || true
docker compose logs --no-color recommender 2>&1 | grep '"msg":"cache"' | sed -E 's/^[^|]*\| //' > "$P/logs/cache-hits.log" || true
docker compose logs --no-color --tail 40 bff 2>&1 | sed -E 's/^[^|]*\| //' > "$P/logs/bff-json-logs.log" || true
docker compose ps --format '{{.Service}}\t{{.Status}}' > "$P/logs/compose-ps.txt"
for s in bff:3101; do :; done
curl -s "http://localhost:${PORT_BFF:-3101}/metrics" | grep -E '^(http_requests_total|bff_upstream_requests_total)' | head -15 > "$P/logs/bff-metrics.txt" || true
for svc in scraper:8081 recommender:8082 conversation:8083; do
  docker compose exec -T "${svc%%:*}" wget -qO- "localhost:${svc##*:}/metrics" 2>/dev/null \
    | grep -E '^(agent_tool_calls_total|llm_latency_seconds_(sum|count)|recommender_cache_total|scraper_products_total|http_requests_total)' > "$P/logs/metrics-${svc%%:*}.txt" || true
done
docker compose exec -T postgres psql -U vsa -d vsa -c "\\d products" -c "\\di" 2>&1 | head -70 > "$P/logs/postgres-schema.txt"

echo "== db performance =="
[ -f docs/db-performance.md ] || bash scripts/db-perf.sh

echo "proof captured in $P"
