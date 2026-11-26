import { expect, type Page } from "@playwright/test";
import { mkdirSync } from "node:fs";

// URLs as the browser sees them (override for the cloud run).
export const DASHBOARD = process.env.DASHBOARD_URL ?? "http://localhost:3100";
export const SHOP = process.env.SHOP_URL ?? "http://localhost:8088";
// The shop URL as the scraper (inside the network) sees it.
export const CRAWL_URL = process.env.CRAWL_URL ?? "http://demo-shop/";
export const SHOP_ORIGIN = new URL(SHOP).origin;
// REAL_LLM=1 (cloud, Bedrock): wording is not deterministic, so assertions rely on tool results instead of text.
export const REAL_LLM = process.env.REAL_LLM === "1";
export const SHOTS = process.env.SHOTS_DIR; // when set, screenshots are written there (proof capture)

export async function shot(page: Page, name: string) {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  await page.screenshot({ path: `${SHOTS}/${name}.png` });
}

/** Waits until the assistant finished replying (input re-enabled, last bubble has text). */
export async function settled(page: Page) {
  await expect(page.getByTestId("vsa-input")).toBeEnabled({ timeout: 90_000 });
  await expect(page.getByTestId("vsa-msg-assistant").last()).not.toHaveText("…", { timeout: 90_000 });
}
