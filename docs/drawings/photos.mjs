// The README's pictures, put together from the running app. With `make demo` running:
//
//   cd web && npm ci && npx playwright install chromium
//   node ../docs/drawings/photos.mjs            # takes the screenshots, then makes docs/images/{hero,shop,phones,engine}.webp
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
  ["Ines Calder", PHONE, { wallet: "/wallet", store: "/s/fern-and-field", pots: "/wallet?view=pots", spending: "/wallet?view=spending" }],
  ["Fern & Field", DESK, { customers: "/dashboard/customers", reports: "/dashboard/reports" }],
  ["Fern & Field", TABLET, { till: "/till" }],
  [null, DESK, { engine: "/demo/engine", move: "/demo/move" }],
];
const ITEMS = [/^Poppy seeds/, /^Herb pot/, /^Garden twine/];
// The demo's own switcher and passing notes are not part of the app.
const HIDE = "[data-sonner-toaster]{visibility:hidden!important}div.pointer-events-none.fixed.inset-x-3.z-40{display:none!important}";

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
}

const data = (path, type) => `data:${type};base64,${readFileSync(path).toString("base64")}`;
const shot = (name) => data(join(SHOTS, `${name}.png`), "image/png");
const logo = readFileSync(join(ROOT, "web/components/shell/logo-paths.ts"), "utf8");
const flap = logo.match(/FLAP = "([^"]+)"/)[1];
const [, , high, word] = logo.match(/width: (\d+), height: (\d+), d: "([^"]+)"/);
const lockup = `<svg class="logo" viewBox="0 0 176 40"><path transform="translate(-15.5 -15) scale(1.111)" d="${flap}"/>
  <path transform="translate(49 4.5) scale(${30 / high})" d="${word}"/></svg>`;

const STYLE = `
@font-face{font-family:H;src:url(${data(join(ROOT, "web/public/fonts/hanken-grotesk.woff2"), "font/woff2")});font-weight:100 900}
*{box-sizing:border-box;margin:0}body{font-family:H;background:transparent;width:1600px}
.stage{position:relative;width:1600px;overflow:hidden;border-radius:28px;background:#0c0c0c;color:#fff}
.stage::before{content:"";position:absolute;inset:0;background:url(${data(join(ROOT, "web/public/art/wallet/hide.webp"), "image/webp")}) center/cover;opacity:.16}
.stage::after{content:"";position:absolute;inset:0;border-radius:28px;box-shadow:inset 0 0 0 1px rgb(255 255 255/.09)}
.pale{background:linear-gradient(160deg,#f1f1f0,#dcdcda);color:#0f0f0f}.pale::before{display:none}
.phone,.screen{position:absolute;background:#050505;box-shadow:0 0 0 1.5px #4a4a4a,0 50px 90px -20px rgb(0 0 0/.65)}
.phone{padding:9px;border-radius:52px}.phone img{display:block;width:100%;border-radius:43px}
.screen{padding:11px;border-radius:26px}.screen img{display:block;width:100%;border-radius:16px}
.pale .screen,.pale .phone{box-shadow:0 0 0 1px #000,0 50px 80px -24px rgb(0 0 0/.42)}
.logo{height:52px;fill:#fff;display:block}h1{font-size:82px;line-height:1.02;letter-spacing:-.035em;font-weight:650}
h1 span{background:linear-gradient(100deg,#fff,#8d8d8d 45%,#efefef);-webkit-background-clip:text;color:transparent}
p{font-size:27px;line-height:1.4;color:#a9a9a9}figcaption{position:absolute;font-size:24px;font-weight:600;letter-spacing:-.01em}
figcaption small{display:block;font-size:19px;font-weight:400;color:#8f8f8f;letter-spacing:0;margin-top:4px}.pale small{color:#6a6a6a}`;
const at = (kind, name, x, y, w) => `<div class="${kind}" style="left:${x}px;top:${y}px;width:${w}px"><img src="${shot(name)}"></div>`;
const words = (x, y, title, line) => `<figcaption style="left:${x}px;top:${y}px">${title}<small>${line}</small></figcaption>`;

const PICTURES = {
  hero: () => `<div class="stage" style="height:800px">${at("screen", "till", 760, 150, 960)}${at("phone", "wallet", 1196, 236, 330)}
    <div style="position:absolute;left:84px;top:84px">${lockup}</div>
    <div style="position:absolute;left:84px;bottom:84px;width:640px"><h1>Big chain loyalty, <span>for every shop.</span></h1>
    <p style="margin-top:28px">Pay, earn and order ahead, all in one app.</p></div></div>`,
  shop: () => `<div class="stage pale" style="height:830px">${at("screen", "reports", 800, 230, 900)}${at("screen", "customers", 76, 170, 900)}
    ${words(76, 58, "The shop's side", "Every sale, every customer who comes back, every payout")}</div>`,
  phones: () => `<div class="stage" style="height:860px">${["wallet", "store", "spending", "pots"].map((name, i) => at("phone", name, 70 + i * 376, i % 2 ? 190 : 150, 332)).join("")}
    ${words(76, 58, "The customer's side", "A wallet, ordering ahead, where the money went, and saving for something")}</div>`,
  engine: () => `<div class="stage pale" style="height:780px">${at("screen", "engine", 76, 190, 712)}${at("screen", "move", 812, 260, 712)}
    ${words(76, 58, "Try to break it", "Hundreds of payments at once with things going wrong, and a shop that changes databases while it sells")}</div>`,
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
