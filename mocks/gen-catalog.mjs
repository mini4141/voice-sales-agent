// Generates mocks/data/products.json and the static demo shop (mocks/demo-shop/site).
// Run once: node mocks/gen-catalog.mjs   (outputs are committed)
import { mkdirSync, writeFileSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(fileURLToPath(import.meta.url));
const site = join(root, "demo-shop", "site");

// [slug, title, category, price(JPY), description, inStock]
const P = [
  ["traillite-2p", "TrailLite 2P Ultralight Tent", "tents", 27800, "Light two-person backpacking tent, only 1.3 kg. Double wall, two doors, packs small. Ideal for two people hiking.", true],
  ["airnest-2", "AirNest 2 Lightweight Tent", "tents", 22800, "Lightweight tent for two people at 1.6 kg. Quick pitch, roomy porch, great value for weekend trips.", true],
  ["solo-bivy-1p", "Solo Bivy 1P Tent", "tents", 15800, "Minimal one-person bivy tent, 0.9 kg. Fast setup for solo trips.", true],
  ["summit-3p-4s", "Summit 3P Four-Season Tent", "tents", 68000, "Sturdy three-person four-season mountaineering tent, 3.2 kg. Handles snow and wind.", true],
  ["familydome-6p", "FamilyDome 6P Camping Tent", "tents", 45800, "Spacious six-person family dome tent with two rooms, 9.5 kg. Car camping.", true],
  ["cloudpeak-2p", "CloudPeak 2P Ultralight Tent", "tents", 34800, "Premium light tent for two people, 1.1 kg, carbon poles, two-person shelter for fast hikers.", true],
  ["basecamp-4p", "Basecamp 4P Tent", "tents", 38000, "Four-person tent with tall walls and big vestibule, 4.8 kg. Group camping.", false],
  ["quickpop-2p", "QuickPop 2P Light Beach Tent", "tents", 12800, "Light pop-up tent for two people, 1.0 kg, sets up in seconds. Beach and festival shelter.", true],
  ["cozy-bag-0", "Cozy Down Sleeping Bag 0C", "sleeping", 29800, "Warm down sleeping bag rated to 0 degrees, 900 g, compressible.", true],
  ["summer-bag-10", "Summer Sleeping Bag 10C", "sleeping", 9800, "Light synthetic sleeping bag for summer camping, 700 g.", true],
  ["airmat-ul", "AirMat UL Sleeping Pad", "sleeping", 11800, "Ultralight inflatable sleeping pad, 380 g, insulated.", true],
  ["foam-pad", "FoamPad Closed Cell Pad", "sleeping", 3980, "Durable foam sleeping pad, 400 g, never punctures.", true],
  ["pillow-inflate", "Inflatable Camp Pillow", "sleeping", 2480, "Compact inflatable pillow, 60 g.", true],
  ["quilt-ul", "Trail Quilt 5C", "sleeping", 24800, "Ultralight backpacking quilt, 550 g, down fill.", true],
  ["pack-45", "Ridge 45L Backpack", "packs", 21800, "45 litre hiking backpack with rain cover, 1.2 kg, adjustable back system.", true],
  ["pack-65", "Expedition 65L Backpack", "packs", 32800, "65 litre trekking pack for multi-day trips, 1.9 kg.", true],
  ["daypack-20", "Daypack 20L", "packs", 6800, "Simple 20 litre daypack for day hikes.", true],
  ["pack-30-ul", "Fastpack 30L Ultralight Pack", "packs", 17800, "30 litre ultralight pack, 600 g.", true],
  ["dry-bag-set", "Dry Bag Set (3 pcs)", "packs", 2980, "Waterproof dry bags 5L, 10L and 20L.", true],
  ["hip-belt-pouch", "Hip Belt Pouch", "packs", 1980, "Quick access pouch for snacks and phone.", true],
  ["stove-ul", "PocketFire Ultralight Stove", "cooking", 4980, "Compact gas stove, 85 g, boils water in three minutes.", true],
  ["pot-set", "Titanium Pot Set 900ml", "cooking", 7480, "Titanium cook pot with lid and handle, 130 g.", true],
  ["spork-ti", "Titanium Spork", "cooking", 980, "Light titanium spork, 17 g.", true],
  ["water-filter", "ClearFlow Water Filter", "cooking", 5980, "Squeeze water filter removes bacteria and protozoa.", true],
  ["gas-canister", "Gas Canister 230g", "cooking", 780, "Isobutane propane gas canister.", true],
  ["mug-insul", "Insulated Camp Mug", "cooking", 2280, "Double wall stainless mug, keeps drinks hot.", true],
  ["rain-jacket", "StormShell Rain Jacket", "apparel", 24800, "Waterproof breathable rain jacket, 320 g.", true],
  ["down-jacket", "Aurora Down Jacket", "apparel", 19800, "Warm packable down jacket, 280 g.", true],
  ["hiking-pants", "Trail Hiking Pants", "apparel", 8800, "Stretch quick dry hiking pants.", true],
  ["merino-tee", "Merino Base Layer Tee", "apparel", 6800, "Merino wool tee, odour resistant.", true],
  ["sun-hat", "Wide Brim Sun Hat", "apparel", 3480, "Breathable sun hat with chin strap.", true],
  ["hiking-socks", "Hiking Socks 2-Pack", "apparel", 2480, "Cushioned merino hiking socks.", true],
  ["headlamp-300", "BeamPro 300 Headlamp", "accessories", 4980, "Rechargeable 300 lumen headlamp, 70 g.", true],
  ["trek-poles", "CarbonLite Trekking Poles", "accessories", 12800, "Folding carbon trekking poles, 450 g pair.", true],
  ["compass", "Field Compass", "accessories", 1980, "Reliable baseplate compass.", true],
  ["first-aid", "Trail First Aid Kit", "accessories", 3280, "Compact first aid kit for hikers.", true],
  ["power-bank", "Solar Power Bank 10000", "accessories", 5480, "Water resistant power bank with solar panel.", true],
  ["tent-footprint", "Footprint for 2P Tents", "accessories", 4280, "Ground sheet that protects the floor of two-person tents.", true],
  ["repair-kit", "Gear Repair Kit", "accessories", 1280, "Patches, tape and cord for field repairs.", true],
  ["camp-chair", "FlexLite Camp Chair", "accessories", 8980, "Packable lightweight camp chair, 900 g.", true],
];

const cats = ["tents", "sleeping", "packs", "cooking", "apparel", "accessories"];
const color = { tents: "#2f7d5b", sleeping: "#5b6fb5", packs: "#b5703a", cooking: "#b54a4a", apparel: "#8a5bb5", accessories: "#4a8fa8" };
const yen = (n) => "¥" + n.toLocaleString("en-US");
const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;");
const noJsonLd = new Set(["compass", "repair-kit"]); // exercise the HTML fallback selectors

const products = P.map(([slug, title, category, price, description, inStock], i) => ({
  id: i + 1, slug, title, category, price, currency: "JPY", description, inStock, sku: `DOS-${String(i + 1).padStart(3, "0")}`,
}));
mkdirSync(join(root, "data"), { recursive: true });
writeFileSync(join(root, "data", "products.json"), JSON.stringify(products, null, 2) + "\n");

rmSync(site, { recursive: true, force: true });
for (const d of ["products", "category", "img"]) mkdirSync(join(site, d), { recursive: true });

const widget = `<script src="__WIDGET_SRC__" data-api="__API_BASE__" async></script>`;
const page = (title, body, up = "") => `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${esc(title)}</title>
<style>body{font-family:system-ui,sans-serif;max-width:960px;margin:0 auto;padding:16px;color:#222}
a{color:#2f7d5b}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:16px;list-style:none;padding:0}
.card{border:1px solid #ddd;border-radius:8px;padding:8px}.card img{width:100%}header{border-bottom:2px solid #2f7d5b;margin-bottom:16px}</style>
</head><body><header><h1><a href="${up}index.html">Demo Outdoor Shop</a></h1></header>${body}
<footer><p>Demo Outdoor Shop &mdash; a fictional store used for demos.</p></footer>${widget}</body></html>`;

for (const p of products) {
  writeFileSync(join(site, "img", `${p.slug}.svg`),
    `<svg xmlns="http://www.w3.org/2000/svg" width="400" height="300"><rect width="400" height="300" fill="${color[p.category]}"/><text x="200" y="150" font-size="22" fill="#fff" text-anchor="middle" font-family="sans-serif">${esc(p.title)}</text></svg>`);
  const avail = p.inStock ? "https://schema.org/InStock" : "https://schema.org/OutOfStock";
  const ld = {
    "@context": "https://schema.org", "@type": "Product", name: p.title, description: p.description, sku: p.sku,
    category: p.category, image: `__PUBLIC_BASE__/img/${p.slug}.svg`, url: `__PUBLIC_BASE__/products/${p.slug}.html`,
    brand: { "@type": "Brand", name: "Demo Outdoor" },
    offers: { "@type": "Offer", price: String(p.price), priceCurrency: p.currency, availability: avail },
  };
  const ldTag = noJsonLd.has(p.slug) ? "" : `<script type="application/ld+json">${JSON.stringify(ld)}</script>`;
  const body = `${ldTag}<div class="product" data-sku="${p.sku}"><p><a href="../category/${p.category}.html">${p.category}</a></p>
<h1 class="product-title">${esc(p.title)}</h1><img class="product-image" src="../img/${p.slug}.svg" alt="${esc(p.title)}" width="400">
<p class="description">${esc(p.description)}</p><p><span class="price" data-currency="${p.currency}" data-amount="${p.price}">${yen(p.price)}</span>
<span class="stock">${p.inStock ? "In stock" : "Out of stock"}</span></p><span class="category" hidden>${p.category}</span></div>`;
  writeFileSync(join(site, "products", `${p.slug}.html`), page(p.title, body, "../"));
}
for (const c of cats) {
  const items = products.filter((p) => p.category === c)
    .map((p) => `<li class="card"><a href="../products/${p.slug}.html"><img src="../img/${p.slug}.svg" alt=""><br>${esc(p.title)}</a><br>${yen(p.price)}</li>`).join("");
  writeFileSync(join(site, "category", `${c}.html`), page(c, `<h2>${c}</h2><ul class="grid">${items}</ul>`, "../"));
}
const idx = `<p>Gear for hiking and camping. Ask the assistant in the corner for help choosing.</p><ul>${cats.map((c) => `<li><a href="category/${c}.html">${c}</a></li>`).join("")}</ul>`;
writeFileSync(join(site, "index.html"), page("Demo Outdoor Shop", idx));
writeFileSync(join(site, "robots.txt"), "User-agent: *\nDisallow: /checkout\nAllow: /\n");
console.log(`generated ${products.length} products`);
