#!/usr/bin/env bash
# Generates docs/db-performance.md with real EXPLAIN ANALYZE output (before/after) for:
#   1. pgvector similarity search  (no index -> HNSW)
#   2. conversation analytics funnel (no index -> composite (merchant_id, started_at))
# plus the Redis recommendation cache hit rate. Uses synthetic rows under temporary merchants and removes them.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=docs/db-performance.md
PSQL="docker compose exec -T postgres psql -U vsa -d vsa -v ON_ERROR_STOP=1 -X -q"
PROD_ROWS=${PROD_ROWS:-20000}
CONV_ROWS=${CONV_ROWS:-200000}

q() { $PSQL -c "$1"; }
plan() { for i in 1 2; do out=$(printf "%s" "EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF) $1" | $PSQL -At); done; printf "%s
" "$out"; } # 2nd run = warm cache; query goes via stdin (the vector literal is ~20 KB)

echo "seeding synthetic data (${PROD_ROWS} products, ${CONV_ROWS} conversations)..."
q "DELETE FROM messages WHERE conversation_id IN (SELECT id FROM conversations WHERE merchant_id BETWEEN 999000 AND 999100); DELETE FROM conversations WHERE merchant_id BETWEEN 999000 AND 999100; DELETE FROM merchants WHERE id BETWEEN 999000 AND 999100"
q "INSERT INTO merchants (id, name, widget_key, created_at, updated_at)
   SELECT 999000 + g, 'perf ' || g, 'perf-' || g, now(), now() FROM generate_series(1, 50) g"

# --- 1. vector search -------------------------------------------------------
q "DROP INDEX IF EXISTS index_products_on_embedding_hnsw"
q "INSERT INTO products (merchant_id, external_id, title, price_minor, category, embedding)
   SELECT 999001, 'p' || g, 'Synthetic product ' || g, (random() * 100000)::bigint, 'cat' || (g % 8),
          ('[' || array_to_string(ARRAY(SELECT random() - 0.5 FROM generate_series(1, 1024) WHERE g > 0), ',') || ']')::vector
   FROM generate_series(1, ${PROD_ROWS}) g"
q "VACUUM ANALYZE products"
# The planner can only use the HNSW index when the query vector is a constant, so fetch it as a literal first.
VEC_LIT=$($PSQL -At -c "SELECT embedding FROM products WHERE merchant_id = 999001 AND external_id = 'p7'")
VSQL="SELECT id FROM products WHERE merchant_id = 999001 AND embedding IS NOT NULL ORDER BY embedding <=> '${VEC_LIT}' LIMIT 12"
VSQL_SHOW="SELECT id FROM products WHERE merchant_id = 999001 AND embedding IS NOT NULL ORDER BY embedding <=> '[1024-float query vector]'::vector LIMIT 12"
V_BEFORE=$(plan "$VSQL")
q "SET maintenance_work_mem = 512000; CREATE INDEX index_products_on_embedding_hnsw ON products USING hnsw (embedding vector_cosine_ops)"
q "VACUUM ANALYZE products"
V_AFTER=$(plan "$VSQL")

# --- 2. conversation analytics ----------------------------------------------
q "DROP INDEX IF EXISTS index_conversations_on_merchant_id_and_started_at"
q "INSERT INTO conversations (merchant_id, started_at, turns, recommendations_shown, add_to_cart, checkout_started)
   SELECT 999000 + (g % 50) + 1, now() - random() * interval '90 days', (random() * 8)::int, (random() * 3)::int,
          (random() < 0.3)::int, (random() < 0.1)::int
   FROM generate_series(1, ${CONV_ROWS}) g"
q "VACUUM ANALYZE conversations"
CSQL="SELECT count(*), count(*) FILTER (WHERE recommendations_shown > 0), count(*) FILTER (WHERE add_to_cart > 0),
      count(*) FILTER (WHERE checkout_started > 0), coalesce(avg(turns), 0)
      FROM conversations WHERE merchant_id = 999001 AND started_at BETWEEN now() - interval '7 days' AND now()"
C_BEFORE=$(plan "$CSQL")
q "CREATE INDEX index_conversations_on_merchant_id_and_started_at ON conversations (merchant_id, started_at)"
q "VACUUM ANALYZE conversations"
C_AFTER=$(plan "$CSQL")

# --- cleanup -------------------------------------------------------------------
q "DELETE FROM messages WHERE conversation_id IN (SELECT id FROM conversations WHERE merchant_id BETWEEN 999000 AND 999100); DELETE FROM conversations WHERE merchant_id BETWEEN 999000 AND 999100; DELETE FROM merchants WHERE id BETWEEN 999000 AND 999100"
q "VACUUM ANALYZE products"
q "VACUUM ANALYZE conversations"

# --- 3. Redis cache hit rate ---------------------------------------------------
echo "driving the recommendation cache..."
before_hit=$(docker compose exec -T recommender wget -qO- localhost:8082/metrics | awk '/^recommender_cache_total\{result="hit"\}/ {print $2}'); before_hit=${before_hit:-0}
before_miss=$(docker compose exec -T recommender wget -qO- localhost:8082/metrics | awk '/^recommender_cache_total\{result="miss"\}/ {print $2}'); before_miss=${before_miss:-0}
node scripts/cache-demo.mjs 10 >/dev/null
metrics=$(docker compose exec -T recommender wget -qO- localhost:8082/metrics)
hit=$(echo "$metrics" | awk '/^recommender_cache_total\{result="hit"\}/ {print $2}'); hit=$((${hit:-0} - ${before_hit%.*}))
miss=$(echo "$metrics" | awk '/^recommender_cache_total\{result="miss"\}/ {print $2}'); miss=$((${miss:-0} - ${before_miss%.*}))
total=$((hit + miss))
ratio=$(awk -v h="$hit" -v t="$total" 'BEGIN { if (t == 0) print "n/a"; else printf "%.1f%%", 100 * h / t }')

{
cat <<MD
# Database performance

Generated by \`scripts/db-perf.sh\` against the local Postgres 17 + pgvector 0.8 container. Synthetic rows live under
temporary merchants (ids 999001+) and are deleted afterwards. All numbers below are real \`EXPLAIN (ANALYZE, BUFFERS)\` output.

## 1. Vector search: HNSW index

Hottest read path: the recommender's filtered cosine search (\`ORDER BY embedding <=> query LIMIT k\`) over ${PROD_ROWS} products of one merchant.

\`\`\`sql
${VSQL_SHOW}
\`\`\`

**Before (no vector index): sequential scan + top-N sort**

\`\`\`
${V_BEFORE}
\`\`\`

**After (\`CREATE INDEX ... USING hnsw (embedding vector_cosine_ops)\`)**

\`\`\`
${V_AFTER}
\`\`\`

## 2. Conversation analytics: composite index

Hottest dashboard query: the conversion funnel for one merchant over a time range (${CONV_ROWS} conversations across 50 merchants, 90 days).

\`\`\`sql
${CSQL}
\`\`\`

**Before (no index on conversations): sequential scan of every merchant's rows**

\`\`\`
${C_BEFORE}
\`\`\`

**After (\`CREATE INDEX ... ON conversations (merchant_id, started_at)\`)**

\`\`\`
${C_AFTER}
\`\`\`

## 3. Redis recommendation cache

\`POST /recommend\` results are cached in Redis for 5 minutes, keyed by merchant + normalised query + filters + k, and invalidated
(a version counter) whenever the merchant catalogue is re-indexed. Driven by \`scripts/cache-demo.mjs\`: 10 distinct queries x 10 rounds
through the widget API.

| Metric | Value |
|---|---|
| cache hits | ${hit} |
| cache misses | ${miss} |
| hit ratio | ${ratio} |

Exposed to Prometheus as \`recommender_cache_total{result="hit|miss"}\`; hit ratio = \`sum(rate(recommender_cache_total{result="hit"}[5m])) / sum(rate(recommender_cache_total[5m]))\`.
MD
} > "$OUT"
echo "wrote $OUT (cache hit ratio $ratio)"
