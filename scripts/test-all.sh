#!/usr/bin/env bash
# Runs every local test layer and exits non-zero on the first failure.
# Reports land in proof/$PHASE/tests (default phase1-local).
#   Go unit | RSpec request specs (in Docker) | Vitest | dashboard typecheck | Playwright e2e | Shopify smoke
# Set SKIP_E2E=1 to skip the layers that need the full running stack (used by CI jobs that run them separately).
set -euo pipefail
cd "$(dirname "$0")/.."
PHASE=${PHASE:-phase1-local}
OUT="proof/$PHASE/tests"
mkdir -p "$OUT"
[ -f .env ] || cp .env.example .env
set -a; . ./.env; set +a

step() { printf '\n=== %s ===\n' "$1"; }

step "Go unit tests (recommender ranking, agent tool dispatch with mock LLM, scraper fixture parse)"
(cd services && go vet ./... && go test ./... -v -count=1) 2>&1 | tee "$OUT/go-test.log"
(cd mocks/shopify && go vet ./...)

step "RSpec request specs (Rails BFF, in Docker)"
docker compose up -d postgres redis >/dev/null
docker compose build bff >/dev/null
MSYS_NO_PATHCONV=1 docker compose run --rm --no-deps -v "$(pwd -W 2>/dev/null || pwd)/$OUT:/out" \
  -e RAILS_ENV=test -e OTEL_EXPORTER_OTLP_ENDPOINT= -e DATABASE_URL=postgres://vsa:vsa@postgres:5432/vsa_test -e REDIS_URL=redis://redis:6379/1 \
  bff sh -c "bundle exec rails db:migrate >/dev/null && bundle exec rspec --format documentation --format RspecJunitFormatter --out /out/rspec-junit.xml" \
  2>&1 | tee "$OUT/rspec.log"

step "Vitest (widget store + product card)"
(cd web/widget && pnpm install --frozen-lockfile >/dev/null && pnpm exec vitest run --reporter=verbose --reporter=junit --outputFile.junit="../../$OUT/vitest-junit.xml" && pnpm build) 2>&1 | tee "$OUT/vitest.log"

step "Dashboard typecheck"
(cd web/dashboard && pnpm install --frozen-lockfile >/dev/null && pnpm typecheck) 2>&1 | tee "$OUT/dashboard-typecheck.log"

if [ "${SKIP_E2E:-0}" != "1" ]; then
  step "Playwright e2e (demo story + voice) against the running stack"
  curl -fs "http://localhost:${PORT_BFF:-3101}/healthz" >/dev/null || SKIP_SEED=1 bash scripts/dev-up.sh
  (cd e2e && pnpm install --frozen-lockfile >/dev/null && pnpm exec playwright install chromium >/dev/null \
    && PROOF_DIR="../proof/$PHASE" pnpm exec playwright test) 2>&1 | tee "$OUT/playwright.log"

  step "Shopify import + webhook smoke"
  node scripts/smoke-shopify.mjs 2>&1 | tee "$OUT/shopify-smoke.log"
fi

printf '\nALL TESTS PASSED\n'
