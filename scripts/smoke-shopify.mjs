// Shopify path smoke test: GraphQL import (paginated) + products/update webhook changes a price.
// Usage: node scripts/smoke-shopify.mjs   (env: API, SHOPIFY_MOCK)
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const API = process.env.API ?? `http://localhost:${process.env.PORT_BFF ?? 3101}`;
const MOCK = process.env.SHOPIFY_MOCK ?? `http://localhost:${process.env.PORT_SHOPIFY ?? 8089}`;
const env = { ...process.env, SOURCE: "shopify", EMAIL: "shopify@example.com", ORIGINS: "http://localhost:8088" };

console.log(execFileSync(process.execPath, ["scripts/seed.mjs"], { env }).toString().trim());
const demo = JSON.parse(readFileSync(".local/demo-shopify.json", "utf8"));

const login = await fetch(`${API}/api/auth/login`, {
  method: "POST", headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ email: demo.email, password: demo.password }),
});
const cookie = login.headers.getSetCookie().find((c) => c.startsWith("vsa_token=")).split(";")[0];
const products = async () => (await (await fetch(`${API}/api/merchant/products?limit=200`, { headers: { Cookie: cookie } })).json());
const find = (p) => p.products.find((x) => x.title.startsWith("TrailLite"));

const target = 15000 + Math.floor(Math.random() * 5000); // new price each run keeps the check meaningful
const before = await products();
console.log(`shopify import: ${before.total} products, TrailLite price before = ${find(before).price_minor}`);

const res = await fetch(`${MOCK}/admin/simulate/products-update`, {
  method: "POST", headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ id: 1, price: target, shop: "demo.myshopify.com" }),
});
console.log(`webhook fired via mock Shopify -> Rails -> scraper: ${await res.text()}`);

let after;
for (let i = 0; i < 20; i++) {
  after = await products();
  if (find(after).price_minor === target) break;
  await new Promise((s) => setTimeout(s, 500));
}
console.log(`TrailLite price after webhook = ${find(after).price_minor}`);
if (before.total !== 40 || find(after).price_minor !== target) {
  console.error("SHOPIFY SMOKE FAILED");
  process.exit(1);
}
console.log("SHOPIFY SMOKE OK: both paths produce products, webhook updated a price");
