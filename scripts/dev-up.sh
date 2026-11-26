#!/usr/bin/env bash
# Start the whole stack locally (Docker Compose), wait until healthy, then seed demo data.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || cp .env.example .env
set -a; . ./.env; set +a
docker compose up -d --build
echo "waiting for the BFF..."
for i in $(seq 1 90); do
  curl -fs "http://localhost:${PORT_BFF:-3101}/healthz" >/dev/null 2>&1 && break
  sleep 2
done
curl -fs "http://localhost:${PORT_BFF:-3101}/healthz" >/dev/null || { echo "BFF did not become healthy"; docker compose logs bff | tail -30; exit 1; }
[ "${SKIP_SEED:-0}" = "1" ] || node scripts/seed.mjs
echo "dashboard  http://localhost:${PORT_DASHBOARD:-3100}"
echo "demo shop  http://localhost:${PORT_DEMO_SHOP:-8088}/?vsa_key=\$(widget key in .local/demo-crawl.json)"
echo "jaeger     http://localhost:16686   prometheus http://localhost:9090"
