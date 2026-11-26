import { expect, test } from "@playwright/test";
import { CRAWL_URL, DASHBOARD, REAL_LLM, SHOP, SHOP_ORIGIN, settled, shot } from "./env";

// The demo story: onboard "Demo Outdoor Shop" -> widget conversation -> recommendation ->
// add to cart -> checkout -> the dashboard funnel shows the conversation.
test("demo story in text mode, then the dashboard funnel", async ({ page, context }) => {
  const email = `owner+${Date.now()}@example.com`;

  // F1: sign up and onboard
  await page.goto(`${DASHBOARD}/signup`);
  await page.fill("#merchant_name", "Demo Outdoor Shop");
  await page.fill("#email", email);
  await page.fill("#password", "demo-password-1");
  await page.getByRole("button", { name: "Sign up" }).click();
  await expect(page.getByTestId("wizard")).toBeVisible();

  await page.fill("#shop_url", CRAWL_URL);
  await shot(page, "01-onboarding");
  await page.getByTestId("next").click();
  await page.fill("#persona_name", "Aki");
  await page.getByTestId("next").click();
  await page.fill("#origins", SHOP_ORIGIN);
  await page.getByTestId("finish").click();

  // F2: crawl progress ends with every product indexed
  await expect(page.getByTestId("crawl-status")).toBeVisible();
  await expect(page.getByTestId("crawl-result")).toHaveText("40 products indexed", { timeout: 60_000 });
  await shot(page, "02-crawl-progress");
  const key = (await page.getByTestId("widget-key").textContent())!.trim();
  expect(key).toMatch(/^wk_/);

  await page.goto(`${DASHBOARD}/products`);
  await expect(page.getByTestId("product-count")).toContainText("40 products, 40 indexed");
  await shot(page, "03-products");

  // F5: shopper talks to the widget on the demo shop (text mode)
  const shop = await context.newPage();
  await shop.goto(`${SHOP}/?vsa_key=${key}`);
  await shop.getByTestId("vsa-launcher").click();
  await shop.getByTestId("vsa-input").fill("I need a light tent for two people under ¥30,000");
  await shop.getByTestId("vsa-send").click();
  if (REAL_LLM) await expect(shop.getByTestId("vsa-card").first()).toBeVisible({ timeout: 90_000 });
  else await expect(shop.getByTestId("vsa-card")).toHaveCount(3, { timeout: 30_000 });
  await settled(shop);
  await expect(shop.getByTestId("vsa-card").first()).toContainText(/tent/i);
  await shot(shop, "04-widget-recommendations");

  // add to cart (button), then drawer
  await shop.getByTestId("vsa-add").first().click();
  await expect(shop.getByTestId("vsa-cart-count")).toHaveText("1");
  await shop.getByTestId("vsa-cart-toggle").click();
  await expect(shop.getByTestId("vsa-cart")).toContainText("Tent");
  await shot(shop, "05-widget-cart");
  await shop.getByTestId("vsa-cart-toggle").click();

  // F4: checkout through the agent
  await shop.getByTestId("vsa-input").fill("I will take it, checkout please");
  await shop.getByTestId("vsa-send").click();
  await settled(shop); // real LLM wording varies; the funnel below proves checkout started
  if (!REAL_LLM) await expect(shop.getByTestId("vsa-messages")).toContainText("starting checkout");

  // F6: analytics funnel 1/1/1/1
  await page.goto(`${DASHBOARD}/dashboard`);
  await expect(page.getByTestId("funnel-conversations")).toHaveText("1");
  await expect(page.getByTestId("funnel-recommendation")).toHaveText("1");
  await expect(page.getByTestId("funnel-cart")).toHaveText("1");
  await expect(page.getByTestId("funnel-checkout")).toHaveText("1");
  await shot(page, "06-funnel");

  await page.getByTestId("conversations").getByRole("link").first().click();
  await expect(page.getByTestId("transcript")).toContainText(REAL_LLM ? "recommend" : "search_products → recommend");
  await shot(page, "07-transcript");
});

// Voice: Web Speech API is stubbed (headless Chromium has no recogniser); the widget code path is the real one.
test("voice mode: mic button feeds a transcript into the conversation", async ({ page, request }) => {
  const email = `voice+${Date.now()}@example.com`;
  await page.goto(`${DASHBOARD}/signup`);
  await page.fill("#email", email);
  await page.fill("#password", "demo-password-1");
  await page.getByRole("button", { name: "Sign up" }).click();
  await page.fill("#shop_url", CRAWL_URL);
  await page.getByTestId("next").click();
  await page.getByTestId("next").click();
  await page.fill("#origins", SHOP_ORIGIN);
  await page.getByTestId("finish").click();
  await expect(page.getByTestId("crawl-result")).toHaveText("40 products indexed", { timeout: 60_000 });
  const key = (await page.getByTestId("widget-key").textContent())!.trim();
  void request;

  const shop = await page.context().newPage();
  await shop.addInitScript(() => {
    class FakeRecognition {
      lang = ""; interimResults = false;
      onresult: ((e: unknown) => void) | null = null; onend: (() => void) | null = null; onerror: (() => void) | null = null;
      start() {
        setTimeout(() => this.onresult?.({ results: [[{ transcript: "show me a warm sleeping bag" }]] }), 1500);
        setTimeout(() => this.onend?.(), 1700);
      }
      stop() { this.onend?.(); }
    }
    (window as unknown as Record<string, unknown>).webkitSpeechRecognition = FakeRecognition;
  });
  await shop.goto(`${SHOP}/?vsa_key=${key}`);
  await shop.getByTestId("vsa-launcher").click();
  await shop.getByTestId("vsa-mic").click();
  await expect(shop.getByTestId("vsa-mic")).toContainText("Listening");
  await shot(shop, "09-widget-voice-listening");
  await expect(shop.getByTestId("vsa-msg-user").last()).toContainText("warm sleeping bag", { timeout: 10_000 });
  await expect(shop.getByTestId("vsa-card").first()).toBeVisible({ timeout: 90_000 });
  await settled(shop);
  await shot(shop, "10-widget-voice-result");
});
