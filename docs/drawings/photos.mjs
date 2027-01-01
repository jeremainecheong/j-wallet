// The README's pictures, put together from the running app. With `make demo` running:
//
//   cd web && npm ci && npx playwright install chromium
//   node ../docs/drawings/photos.mjs            # takes the screenshots, then makes docs/images/{till,shop,phones,engine}.webp
//   node ../docs/drawings/photos.mjs --keep     # only puts them together again, from the last screenshots
import { readFileSync, mkdirSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = fileURLToPath(new URL("../../", import.meta.url));
const { chromium } = createRequire(join(ROOT, "web/package.json"))("playwright");
const SHOTS = join(tmpdir(), "jwallet-photos");
const SITE = process.env.BASE_URL ?? "http://localhost:3000";

const PHONE = { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true };
const DESK = { viewport: { width: 1360, height: 850 } };
const TABLET = { viewport: { width: 1180, height: 768 } };
// Who walks in (as named on /demo), on what, and the pages to photograph.
const VISITS = [
  ["Ines Calder", PHONE, { wallet: "/wallet", cards: "/wallet?view=cards", store: "/s/fern-and-field", pots: "/wallet?view=pots", spending: "/wallet?view=spending" }],
  ["Fern & Field", DESK, { customers: "/dashboard/customers", reports: "/dashboard/reports" }],
  ["Fern & Field", TABLET, { till: "/till" }],
  [null, DESK, { engine: "/demo/engine", move: "/demo/move" }],
];
const ITEMS = [/^Poppy seeds/, /^Herb pot/, /^Garden twine/];
// The demo's own switcher and passing notes are not part of the app.
const HIDE = "[data-sonner-toaster]{visibility:hidden!important}[data-dock],div.pointer-events-none.fixed.inset-x-3.z-40{display:none!important}";

async function shoot(browser) {
  for (const [door, device, pages] of VISITS) {
    const context = await browser.newContext({ baseURL: SITE, deviceScaleFactor: 2, locale: "en-US", colorScheme: "light", ...device });
    const page = await context.newPage();
    if (door !== null) {
      await page.goto("/demo");
      await page.getByRole("button", { name: door }).click();
      await page.waitForURL((url) => !url.pathname.startsWith("/demo"));
    }
    for (const [name, path] of Object.entries(pages)) {
      await page.goto(path);
      await page.addStyleTag({ content: HIDE });
      if (name === "till") await ringUp(page);
      if (name === "spending") await fullMonth(page);
      if (name === "engine") await fire(page);
      if (name === "move") await replay(page);
      await page.waitForTimeout(2500); // figures count up, pictures load
      await page.screenshot({ path: join(SHOTS, `${name}.png`) });
    }
    await context.close();
  }
}

// Picks the counter and who is selling (every demo PIN is 1234), then puts a few things on the sale.
async function ringUp(page) {
  await page.getByRole("button", { name: "Front counter", exact: true }).click();
  await page.getByRole("button", { name: /Tilda Crewe/ }).click();
  await page.keyboard.type("1234", { delay: 80 });
  const early = page.getByRole("button", { name: "Only sell for now" }); // out of working hours it asks whether the shift starts
  await early.or(page.getByRole("button", { name: ITEMS[0] }).first()).waitFor();
  if (await early.isVisible()) await early.click();
  for (const item of ITEMS) {
    await page.getByRole("button", { name: item }).first().click();
    const add = page.getByRole("dialog").getByRole("button", { name: /^Add/ }); // an item with choices asks first
    await page.waitForTimeout(500);
    if (await add.isVisible()) await add.click();
    await add.waitFor({ state: "hidden" });
  }
}

// The month before, because the first days of a month have little to show.
async function fullMonth(page) {
  const before = new Date();
  before.setUTCDate(0);
  await page.getByRole("button", { name: new RegExp(`^${before.toLocaleString("en-US", { month: "short", timeZone: "UTC" })}`) }).first().click();
}

// A burst of payments, photographed once the last one has landed.
async function fire(page) {
  await page.getByText("Answers get lost", { exact: true }).click();
  await page.getByRole("button", { name: /^Fire/ }).click();
  await page.getByRole("button", { name: "Payments are running" }).waitFor();
  await page.getByRole("button", { name: /^Fire/ }).waitFor({ timeout: 120_000 });
}

// The recorded move, while the shop is still being copied and its customers pay.
async function replay(page) {
  const run = page.getByRole("slider", { name: "Move through the run" });
  await run.evaluate((slider) => slider.scrollIntoView({ block: "end" }));
  const { width } = await run.boundingBox();
  await run.click({ position: { x: width * 0.45, y: 60 } });
  await page.evaluate(() => window.scrollBy({ top: 36, behavior: "instant" })); // past the line of text above the drawing
}

const data = (path, type) => `data:${type};base64,${readFileSync(path).toString("base64")}`;
const shot = (name) => data(join(SHOTS, `${name}.png`), "image/png");

// The app's own colours (web/app/globals.css) and the leather of its wallet.
const STYLE = `
@font-face{font-family:H;src:url(${data(join(ROOT, "web/public/fonts/hanken-grotesk.woff2"), "font/woff2")});font-weight:100 900}
*{box-sizing:border-box;margin:0}body{font-family:H;background:transparent;width:1600px}
.stage{position:relative;width:1600px;overflow:hidden;border-radius:28px;background:linear-gradient(160deg,#eef2eb,#d3dccf);color:#161a17}
.leather{background:url(${data(join(ROOT, "web/public/art/wallet/hide.webp"), "image/webp")}) center/cover}
.phone,.screen{position:absolute;background:#161a17;box-shadow:0 50px 80px -24px rgb(22 26 23/.5)}
.phone{padding:9px;border-radius:52px}.phone img{display:block;width:100%;border-radius:43px}
.screen{padding:11px;border-radius:26px}.screen img{display:block;width:100%;border-radius:16px}
figcaption{position:absolute;font-size:26px;font-weight:600;letter-spacing:-.01em}
figcaption small{display:block;font-size:20px;font-weight:400;color:#4c564d;letter-spacing:0;margin-top:4px}.leather small{color:#161a17}`;
const at = (kind, name, x, y, w) => `<div class="${kind}" style="left:${x}px;top:${y}px;width:${w}px"><img src="${shot(name)}"></div>`;
const words = (x, y, title, line) => `<figcaption style="left:${x}px;top:${y}px">${title}<small>${line}</small></figcaption>`;

const PICTURES = {
  till: () => `<div class="stage" style="height:830px">${at("screen", "till", 76, 170, 1020)}${at("phone", "store", 1190, 110, 330)}
    ${words(76, 58, "Till and online store", "One product list for both")}</div>`,
  shop: () => `<div class="stage" style="height:830px">${at("screen", "reports", 800, 230, 900)}${at("screen", "customers", 76, 170, 900)}
    ${words(76, 58, "Shop dashboard", "Customers and sales reports")}</div>`,
  phones: () => `<div class="stage leather" style="height:860px">${["wallet", "cards", "spending", "pots"].map((name, i) => at("phone", name, 70 + i * 376, i % 2 ? 190 : 150, 332)).join("")}
    ${words(76, 58, "Customer app", "Wallet, cards, spending and savings")}</div>`,
  engine: () => `<div class="stage" style="height:780px">${at("screen", "engine", 76, 190, 712)}${at("screen", "move", 812, 260, 712)}
    ${words(76, 58, "Engine and live migration", "500 concurrent payments with injected failures, and a shop moving to another database")}</div>`,
};

mkdirSync(SHOTS, { recursive: true });
const browser = await chromium.launch();
if (!process.argv.includes("--keep")) await shoot(browser);
const page = await browser.newPage({ viewport: { width: 1600, height: 900 }, deviceScaleFactor: 1.5 });
for (const [name, html] of Object.entries(PICTURES)) {
  await page.setContent(`<style>${STYLE}</style>${html()}`);
  await page.evaluate(() => Promise.all([document.fonts.ready, ...[...document.images].map((image) => image.decode())]));
  const png = await page.locator(".stage").screenshot({ omitBackground: true });
  // The browser itself can write WebP, so nothing else has to be installed.
  const webp = await page.evaluate(async (src) => {
    const image = new Image();
    image.src = src;
    await image.decode();
    const canvas = Object.assign(document.createElement("canvas"), { width: image.width, height: image.height });
    canvas.getContext("2d").drawImage(image, 0, 0);
    return canvas.toDataURL("image/webp", 0.86).split(",")[1];
  }, `data:image/png;base64,${png.toString("base64")}`);
  const file = join(ROOT, `docs/images/${name}.webp`);
  writeFileSync(file, Buffer.from(webp, "base64"));
  console.log(file, `${Math.round(webp.length * 0.75 / 1024)} KB`);
}
await browser.close();
