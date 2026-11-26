// Renders an AWS X-Ray trace (JSON from `aws xray batch-get-traces`) as a waterfall page and screenshots it.
// There is no AWS console login, so this is the "rendered from the CLI JSON" proof.
// Usage: node e2e/tools/render-xray.mjs <batch-get-traces.json> <out.png>
import { readFileSync } from "node:fs";
import { chromium } from "@playwright/test";

const [, , input, output] = process.argv;
const trace = JSON.parse(readFileSync(input, "utf8")).Traces[0];

const rows = [];
const walk = (doc, depth, service) => {
  rows.push({ name: doc.name, service, depth, start: doc.start_time, end: doc.end_time, http: doc.http?.request?.url ?? "", sql: doc.sql ? "sql" : "" });
  for (const sub of doc.subsegments ?? []) walk(sub, depth + 1, service);
};
for (const seg of trace.Segments) {
  const doc = JSON.parse(seg.Document);
  walk(doc, 0, doc.name);
}
rows.sort((a, b) => a.start - b.start || a.depth - b.depth);
const t0 = Math.min(...rows.map((r) => r.start));
const t1 = Math.max(...rows.map((r) => r.end));
const known = new Set(["bff", "conversation", "recommender", "scraper"]);
const services = [...new Set(rows.filter((r) => known.has(r.service)).map((r) => r.service))];
const palette = ["#1f6f4a", "#5b6fb5", "#b5703a", "#8a5bb5", "#b54a4a"];
const color = new Proxy(Object.fromEntries(services.map((s, i) => [s, palette[i % palette.length]])), { get: (t, k) => t[k] ?? "#888" });
const pct = (v) => (((v - t0) / (t1 - t0 || 1)) * 100).toFixed(2);

const html = `<!doctype html><meta charset="utf-8"><style>
body{font:13px system-ui;margin:20px;width:1240px}h1{font-size:18px;margin:0 0 4px}.meta{color:#555;margin-bottom:10px}
.row{display:flex;align-items:center;height:22px;border-bottom:1px solid #eee}.lbl{width:430px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.track{position:relative;flex:1;height:14px}.bar{position:absolute;height:12px;border-radius:3px;min-width:2px}.ms{width:70px;text-align:right;color:#555}
.chip{display:inline-block;padding:1px 8px;border-radius:10px;color:#fff;margin-right:6px}</style>
<h1>AWS X-Ray trace ${trace.Id}</h1>
<div class="meta">duration ${((t1 - t0) * 1000).toFixed(0)} ms · ${rows.length} segments/subsegments · services: ${services.map((s) => `<span class="chip" style="background:${color[s]}">${s}</span>`).join("")}
<br>rendered from <code>aws xray batch-get-traces</code> output</div>
${rows.map((r) => `<div class="row"><div class="lbl" style="padding-left:${r.depth * 14}px"><b style="color:${color[r.service]}">${r.service}</b> ${r.name === r.service ? "" : r.name} ${r.http}</div>
<div class="track"><div class="bar" style="left:${pct(r.start)}%;width:${(((r.end - r.start) / (t1 - t0 || 1)) * 100).toFixed(2)}%;background:${color[r.service]}"></div></div>
<div class="ms">${((r.end - r.start) * 1000).toFixed(1)} ms</div></div>`).join("")}`;

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1280, height: 200 } });
await page.setContent(html);
await page.screenshot({ path: output, fullPage: true });
await browser.close();
console.log(`rendered ${rows.length} rows, services: ${services.join(", ")} -> ${output}`);
