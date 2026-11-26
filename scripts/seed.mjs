// Loads demo data through the public API: signs up (or logs in) the demo merchant,
// configures the widget, crawls the demo shop and waits until every product is indexed.
// Usage: node scripts/seed.mjs   (env: API, SHOP_URL, ORIGINS, EMAIL, PASSWORD, SOURCE)
import { mkdirSync, writeFileSync } from "node:fs";

const API = process.env.API ?? `http://localhost:${process.env.PORT_BFF ?? 3101}`;
const EMAIL = process.env.EMAIL ?? "demo@example.com";
const PASSWORD = process.env.PASSWORD ?? "demo-password-1";
const SOURCE = process.env.SOURCE ?? "crawl";
const SHOP_URL = process.env.SHOP_URL ?? (SOURCE === "shopify" ? "demo.myshopify.com" : "http://demo-shop/");
const ORIGINS = (process.env.ORIGINS ?? `http://localhost:${process.env.PORT_DEMO_SHOP ?? 8088}`).split(",");

let cookie = "";
async function call(method, path, body) {
  const res = await fetch(API + path, {
    method,
    headers: { "Content-Type": "application/json", ...(cookie && { Cookie: cookie }) },
    body: body && JSON.stringify(body),
  });
  const set = res.headers.getSetCookie?.().find((c) => c.startsWith("vsa_token="));
  if (set) cookie = set.split(";")[0];
  const data = await res.json().catch(() => ({}));
  return { status: res.status, data };
}

let r = await call("POST", "/api/auth/signup", { email: EMAIL, password: PASSWORD, merchant_name: "Demo Outdoor Shop" });
if (r.status !== 201) r = await call("POST", "/api/auth/login", { email: EMAIL, password: PASSWORD });
if (![200, 201].includes(r.status)) throw new Error(`auth failed: ${r.status} ${JSON.stringify(r.data)}`);

await call("PATCH", "/api/merchant", {
  shop_url: SHOP_URL,
  shopify_token: SOURCE === "shopify" ? "shpat_mock_token" : undefined,
  persona: { name: "Aki", tone: "friendly", language: "en" },
  allowed_origins: ORIGINS,
});
r = await call("POST", "/api/merchant/crawl", { source: SOURCE });
if (r.status !== 202) throw new Error(`crawl failed: ${r.status} ${JSON.stringify(r.data)}`);

let m;
for (let i = 0; i < 90; i++) {
  await new Promise((s) => setTimeout(s, 1000));
  m = (await call("GET", "/api/merchant")).data;
  if (m.crawl?.status === "done") break;
  if (m.crawl?.status === "failed") throw new Error(`crawl failed: ${m.crawl.error}`);
}
if (m.crawl?.status !== "done") throw new Error("crawl timed out");
console.log(`seeded merchant ${m.id} (${SOURCE}): ${m.crawl.indexed} products indexed, widget key ${m.widget_key}`);
mkdirSync(".local", { recursive: true });
writeFileSync(`.local/demo-${SOURCE}.json`, JSON.stringify({ widget_key: m.widget_key, merchant_id: m.id, email: EMAIL, password: PASSWORD, api: API }, null, 2));
