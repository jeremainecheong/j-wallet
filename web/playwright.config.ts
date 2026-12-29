import { defineConfig, devices } from "@playwright/test";

const LARGE_TEXT = /large-text/;
// Needs a WooCommerce shop next to the demo; see integrations/woocommerce.
const WOOCOMMERCE = /woocommerce/;

// The journeys that must never break, on a phone and on a desktop, against a
// running demo (`make demo`). See "Browser tests" in README.md.
export default defineConfig({
  testDir: "e2e",
  // Buyers and shops are made fresh in every test, so tests do not meet.
  fullyParallel: true,
  workers: 3,
  timeout: 60_000,
  expect: { timeout: 15_000 },
  forbidOnly: Boolean(process.env.CI),
  reporter: [["list"]],
  use: {
    baseURL: process.env.E2E_BASE_URL ?? "http://localhost:3000",
    contextOptions: { reducedMotion: "reduce" },
    screenshot: "only-on-failure",
    trace: "retain-on-failure",
  },
  projects: [
    { name: "phone", testIgnore: [LARGE_TEXT, WOOCOMMERCE], use: { ...devices["Pixel 7"] } },
    { name: "desktop", testIgnore: [LARGE_TEXT, WOOCOMMERCE], use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 900 } } },
    ...(process.env.WOOCOMMERCE_URL ? [{ name: "woocommerce", testMatch: WOOCOMMERCE, use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 900 } } }] : []),
    // A phone whose reader has set text to double size in the browser's settings.
    { name: "large text", testMatch: LARGE_TEXT, use: { viewport: { width: 390, height: 844 }, launchOptions: { args: ["--blink-settings=defaultFontSize=32"] } } },
  ],
});
