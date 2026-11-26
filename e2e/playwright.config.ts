import { defineConfig } from "@playwright/test";

// PROOF_DIR is e.g. ../proof/phase1-local ; reports and screenshots land under it.
const proof = process.env.PROOF_DIR ?? "../proof/phase1-local";

export default defineConfig({
  testDir: "./tests",
  timeout: 240_000,
  workers: 1,
  retries: 0,
  reporter: [
    ["list"],
    ["junit", { outputFile: `${proof}/tests/playwright-junit.xml` }],
    ["html", { outputFolder: `${proof}/tests/playwright-report`, open: "never" }],
  ],
  use: { viewport: { width: 1280, height: 800 }, trace: "off" },
});
