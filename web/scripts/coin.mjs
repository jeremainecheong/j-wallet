// Takes the coin's picture for the home page (public/art/coin.webp): its first moment, exactly as the page itself draws it.
// Run it against a running site after changing components/coin: node scripts/coin.mjs [http://localhost:3000]
import { writeFile } from "node:fs/promises";
import { chromium } from "@playwright/test";

const browser = await chromium.launch({ args: ["--enable-unsafe-swiftshader"] });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2, reducedMotion: "reduce" });
await page.goto(process.argv[2] ?? "http://localhost:3000");
const coin = page.locator("canvas:not(.opacity-0)").first();
await coin.waitFor({ timeout: 30_000 });
await page.waitForTimeout(500);
const url = await coin.evaluate((canvas) => {
  const to = document.createElement("canvas");
  to.width = to.height = 1200;
  const at = to.getContext("2d");
  at.imageSmoothingQuality = "high";
  at.drawImage(canvas, 0, 0, 1200, 1200);
  return to.toDataURL("image/webp", 0.92);
});
await writeFile(new URL("../public/art/coin.webp", import.meta.url), Buffer.from(url.split(",")[1], "base64"));
await browser.close();
