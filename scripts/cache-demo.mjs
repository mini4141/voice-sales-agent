// Drives the recommendation cache: N rounds over a few distinct queries, so most calls are cache hits.
// Usage: node scripts/cache-demo.mjs [rounds]   (needs a seeded demo merchant: .local/demo-crawl.json)
import { readFileSync } from "node:fs";

const API = process.env.API ?? `http://localhost:${process.env.PORT_BFF ?? 3101}`;
const ORIGIN = process.env.ORIGIN ?? "http://localhost:8088";
const { widget_key: key } = JSON.parse(readFileSync(process.env.DEMO_FILE ?? ".local/demo-crawl.json", "utf8"));
const rounds = Number(process.argv[2] ?? 10);
const queries = ["light tent for two", "warm sleeping bag", "backpack for a long trek", "ultralight stove", "rain jacket", "headlamp for night hiking",
  "trekking poles", "water filter", "camp chair", "first aid kit"];

const post = (path, body) => fetch(`${API}/w/${key}${path}`, {
  method: "POST", headers: { "Content-Type": "application/json", Origin: ORIGIN }, body: JSON.stringify(body),
});

let sent = 0;
for (let r = 0; r < rounds; r++) {
  const { id } = await (await post("/conversations", {})).json();
  for (const q of queries) {
    const res = await post(`/conversations/${id}/messages`, { text: q });
    await res.text(); // drain the SSE stream
    sent++;
  }
}
console.log(`sent ${sent} messages (${queries.length} distinct queries x ${rounds} rounds)`);
