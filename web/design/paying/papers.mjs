// What the objects wear: the reader's screen while it asks and when it is paid, and a receipt (demos.py), and the logo that is
// pressed into the leather (foot.py). They are set in our own headline face, so run this again when that or the logo changes.
// PAYING_DIR has tex/ and hanken-grotesk.woff2.
import fs from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";

const { chromium } = createRequire(import.meta.url)("playwright");
const dir = process.env.PAYING_DIR ?? ".";
const face = (file) => `data:font/woff2;base64,${fs.readFileSync(file).toString("base64")}`;
const ours = path.join(import.meta.dirname, "../../public/fonts/jwallet-display.woff2");
const css = `
  @font-face{font-family:D;src:url(${face(ours)});font-weight:600 800}
  @font-face{font-family:H;src:url(${face(path.join(dir, "hanken-grotesk.woff2"))});font-weight:100 900}
  *{box-sizing:border-box;margin:0}
  body{font-family:H;-webkit-font-smoothing:antialiased}`;
const waves = `<svg viewBox="0 0 64 64" width="150" fill="none" stroke="#f7e8ae" stroke-width="6" stroke-linecap="round"><path d="M14 24a16 16 0 0 1 0 16"/><path d="M26 17a30 30 0 0 1 0 30"/><path d="M38 10a44 44 0 0 1 0 44"/></svg>`;
const tick = `<svg viewBox="0 0 64 64" width="230" fill="none" stroke="#1f2e4a" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"><path d="M16 33l11 11 21-23"/></svg>`;
const word = fs.readFileSync(path.join(import.meta.dirname, "../type/wordmark.svg"), "utf8").replace("<svg", '<svg width="2900"').replace(/#455d49/g, "#fff");
const line = ([what, price]) => `<p style="display:flex;justify-content:space-between;padding:12px 0"><span>${what}</span><span>${price}</span></p>`;
const pages = {
  press: [3000, 900, `<body style="background:#000;height:900px;display:grid;place-items:center;line-height:0">${word}</body>`],
  "demo-ask": [760, 560, `<body style="background:#1f2e4a;color:#fff;height:560px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:34px">
    <p style="font:700 204px/1 D">$4.50</p>${waves}</body>`],
  "demo-ok": [760, 560, `<body style="background:#1f2e4a;height:560px;display:grid;place-items:center">
    <div style="width:330px;height:330px;border-radius:50%;background:#f7e8ae;display:grid;place-items:center">${tick}</div></body>`],
  "demo-slip": [620, 1080, `<body style="background:#fdfcf8;color:#20261f;height:1080px;padding:58px 46px;font-size:38px">
    <div style="width:92px;height:92px;border-radius:26px;background:#1f2e4a;margin:0 auto 26px"></div>
    ${[["Honey", "$9.00"], ["Fern card", "$3.50"], ["Candle", "$11.50"]].map(line).join("")}
    <div style="border-top:5px dashed #20261f55;margin:26px 0"></div>
    <p style="display:flex;justify-content:space-between;font:700 70px/1 D"><span>Paid</span><span>$24.00</span></p>
    <div style="margin-top:56px;height:150px;background:repeating-linear-gradient(90deg,#20261f 0 7px,transparent 7px 12px,#20261f 12px 15px,transparent 15px 26px,#20261f 26px 38px,transparent 38px 44px)"></div></body>`],
};

const browser = await chromium.launch();
for (const [name, [width, height, html]] of Object.entries(pages)) {
  const page = await browser.newPage({ viewport: { width, height } });
  await page.setContent(`<style>${css}</style>${html}`);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(150);
  await page.screenshot({ path: path.join(dir, "tex", `${name}.png`) });
  await page.close();
}
await browser.close();
