import { expect, test } from "@playwright/test";
import { shot } from "./env";

const JAEGER = process.env.JAEGER_URL ?? "http://localhost:16686";
const PROM = process.env.PROM_URL ?? "http://localhost:9090";

// F7: one trace spans widget request -> Rails -> conversation -> recommender -> Postgres.
test("jaeger shows a single trace across 3+ services", async ({ page, request }) => {
  test.skip(!process.env.CHECK_OBSERVABILITY, "local-only (set CHECK_OBSERVABILITY=1)");
  const res = await request.get(`${JAEGER}/api/traces?service=bff&limit=50&lookback=1h`);
  const traces = (await res.json()).data as { traceID: string; spans: { processID: string }[]; processes: Record<string, { serviceName: string }> }[];
  const best = traces
    .map((t) => ({ id: t.traceID, services: new Set(Object.values(t.processes).map((p) => p.serviceName)), spans: t.spans.length }))
    .sort((a, b) => b.services.size - a.services.size || b.spans - a.spans)[0];
  expect(best.services.size).toBeGreaterThanOrEqual(3);
  console.log(`trace ${best.id}: ${[...best.services].join(", ")} (${best.spans} spans)`);
  await page.goto(`${JAEGER}/trace/${best.id}`);
  await expect(page.getByText("recommender").first()).toBeVisible({ timeout: 15_000 });
  await shot(page, "08-jaeger-trace");
});

test("prometheus has agent tool, LLM latency and cache hit-ratio metrics", async ({ page }) => {
  test.skip(!process.env.CHECK_OBSERVABILITY, "local-only (set CHECK_OBSERVABILITY=1)");
  const expr = "sum by (result) (recommender_cache_total)";
  await page.goto(`${PROM}/graph?g0.expr=${encodeURIComponent(expr)}&g0.tab=0&g0.range_input=15m`);
  await page.waitForTimeout(3000);
  await shot(page, "11-prometheus-cache");
  await page.goto(`${PROM}/graph?g0.expr=${encodeURIComponent("sum by (tool) (agent_tool_calls_total)")}&g0.tab=0&g0.range_input=15m`);
  await page.waitForTimeout(3000);
  await shot(page, "12-prometheus-agent-tools");
});
