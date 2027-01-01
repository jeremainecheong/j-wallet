// The cursors: node design/cursors/build.mjs draws public/art/cursors (needs Playwright's Chromium).
// One family with the icons: ink, soft corners, and a white edge so they read on any ground. Each is drawn here once and
// written at one and two pixels to the point. Where each one points (its hot spot) is in app/globals.css, "Cursors".
import { chromium } from "playwright";
import { writeFileSync } from "node:fs";

const INK = "#161a17", EDGE = "#ffffff", SAGE = "#8f9d86", BUTTER = "#f7e8ae";
// Every shape twice: a wide white line around it, then itself.
const cut = (d, { fill = INK, edge = 2.6 } = {}) =>
  `<path d="${d}" fill="${EDGE}" stroke="${EDGE}" stroke-width="${edge}" stroke-linejoin="round"/><path d="${d}" fill="${fill}" stroke="${fill}" stroke-width="1" stroke-linejoin="round"/>`;
const line = (d, color = EDGE, width = 1.1) => `<path d="${d}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round"/>`;

const ARROW = "M5.6 4.9 24.4 11.7c1 .4 1 1.7 0 2.1l-7.3 2.8a1 1 0 0 0-.6.6l-2.9 7.5c-.4 1-1.8.9-2.1-.1L4.3 6.2c-.3-.8.5-1.6 1.3-1.3Z";
const PALM = "M13 4c-1.4 0-2.4 1-2.4 2.4v10.9l-2-2.2c-1-1-2.4-1.1-3.4-.3-1 .9-1 2.3-.2 3.3l5.7 7.3c1.2 1.5 2.9 2.4 4.8 2.4h3.7c3.4 0 6.1-2.7 6.1-6.1v-6c0-1.2-1-2.2-2.1-2.2-.6 0-1 .2-1.5.5-.3-1-1.1-1.7-2.1-1.7-.6 0-1.2.3-1.6.7-.4-.8-1.1-1.3-2-1.3-.3 0-.5 0-.7.1V6.4C15.3 5 14.4 4 13 4Z";
const OPEN = "M15.8 4.2c-1.2 0-2.1.9-2.1 2.1v.4c-.4-.3-.9-.5-1.4-.5-1.2 0-2.1.9-2.1 2.1v8.6l-1.6-1.9c-.9-1-2.3-1.2-3.3-.4-1 .8-1.2 2.2-.4 3.3l5.1 7.2c1.2 1.7 3.1 2.7 5.2 2.7h2.6c3.8 0 6.9-3.1 6.9-6.9v-9.2c0-1.2-.9-2.1-2.1-2.1-.5 0-.9.1-1.3.4v-1c0-1.2-.9-2.1-2.1-2.1-.5 0-1 .2-1.4.5-.1-1.8-.9-3.2-2-3.2Z";
const FIST = "M14.6 10.3c-.8 0-1.5.4-1.9 1-.3-.2-.7-.3-1.1-.3-1.1 0-2 .9-2 2v2.6c-1.6-.5-3.3.6-3.3 2.3v1.6c0 1.2.4 2.4 1.2 3.4l2 2.6c1.2 1.5 3 2.4 4.9 2.4h3c3.7 0 6.7-3 6.7-6.7v-5.9c0-1.1-.9-2-2-2-.4 0-.8.1-1.1.3-.2-1-1-1.7-2-1.7-.5 0-1 .2-1.4.5-.3-1.2-1.6-2.1-3-2.1Z";

const DRAWN = {
  arrow: [32, cut(ARROW)],
  hand: [32, cut(PALM) + line("M15.5 15.4v2.4M19.1 15.6v2.3M22.7 16.6v1.7")],
  open: [32, cut(OPEN) + line("M13.8 8.6v6.2M17.9 8.2v6.4M21.5 10.2v4.6")],
  fist: [32, cut(FIST) + line("M12.9 12.6v3M17.1 12.2v3.2M20.7 13.4v2.4")],
  // No: what cannot be pressed now.
  no: [32, `<circle cx="16" cy="16" r="8.6" fill="none" stroke="${EDGE}" stroke-width="6.4"/><path d="m10.2 21.8 11.6-11.6" stroke="${EDGE}" stroke-width="6" /><circle cx="16" cy="16" r="8.6" fill="none" stroke="${INK}" stroke-width="3.2"/><path d="m10.2 21.8 11.6-11.6" stroke="${INK}" stroke-width="3.2"/>`],
  // Reading a chart.
  cross: [32, line("M16 3.5v8.2M16 20.3v8.2M3.5 16h8.2M20.3 16h8.2", EDGE, 4.4) + line("M16 3.5v8.2M16 20.3v8.2M3.5 16h8.2M20.3 16h8.2", INK, 1.9) + `<circle cx="16" cy="16" r="2.6" fill="${EDGE}"/><circle cx="16" cy="16" r="1.6" fill="${INK}"/>`],
  slide: [32, line("M4.6 16h22.8M9.4 10.8 4.2 16l5.2 5.2M22.6 10.8l5.2 5.2-5.2 5.2", EDGE, 5.4) + line("M4.6 16h22.8M9.4 10.8 4.2 16l5.2 5.2M22.6 10.8l5.2 5.2-5.2 5.2", INK, 2.6)],
  // A card on its way to the reader: over Pay.
  card: [44, `<g transform="rotate(-14 22 22)">${cut("M9 13.2h24.4c1.9 0 3.4 1.5 3.4 3.4v13.2c0 1.9-1.5 3.4-3.4 3.4H9c-1.9 0-3.4-1.5-3.4-3.4V16.6c0-1.9 1.5-3.4 3.4-3.4Z", { edge: 3 })}<rect x="9.6" y="18.4" width="6.4" height="5" rx="1.3" fill="${BUTTER}"/><path d="M9.8 29.2h9.6" stroke="${EDGE}" stroke-width="1.5" stroke-linecap="round"/></g><path d="M34.2 7.6c2.3 1 4.1 2.8 5 5.1M32.4 3.2c3.9 1.3 7 4.3 8.5 8.1" fill="none" stroke="${EDGE}" stroke-width="5" stroke-linecap="round"/><path d="M34.2 7.6c2.3 1 4.1 2.8 5 5.1M32.4 3.2c3.9 1.3 7 4.3 8.5 8.1" fill="none" stroke="${INK}" stroke-width="2.1" stroke-linecap="round"/>`],
  // The shop's stamp, over a card that can take one; "stamped" while the button is down.
  stamp: [44, cut("M22 4.4c-4 0-7 2.9-7 6.6 0 2.4 1.2 4.1 2.3 5.6.9 1.3 1.4 2.7 1.4 4.3v2.5h6.6v-2.5c0-1.6.5-3 1.4-4.3 1.1-1.5 2.3-3.2 2.3-5.6 0-3.7-3-6.6-7-6.6ZM11.6 23.6h20.8c1.7 0 3 1.3 3 3v5.2H8.6v-5.2c0-1.7 1.3-3 3-3Z", { edge: 3 }) + `<rect x="9.6" y="34.2" width="24.8" height="4" rx="1.2" fill="${EDGE}" stroke="${EDGE}" stroke-width="3"/><rect x="9.6" y="34.2" width="24.8" height="4" rx="1.2" fill="${SAGE}"/>` + line("M18.6 9.4c.5-1 1.4-1.7 2.6-1.9", EDGE, 1.3)],
  stamped: [44, cut("M22 8.4c-4 0-7 2.9-7 6.6 0 2.4 1.2 4.1 2.3 5.6.9 1.3 1.4 2.7 1.4 4.3v2.5h6.6v-2.5c0-1.6.5-3 1.4-4.3 1.1-1.5 2.3-3.2 2.3-5.6 0-3.7-3-6.6-7-6.6ZM11.6 27.6h20.8c1.7 0 3 1.3 3 3v5.2H8.6v-5.2c0-1.7 1.3-3 3-3Z", { edge: 3 }) + `<rect x="9.6" y="38" width="24.8" height="1.6" rx=".8" fill="${SAGE}"/>` + line("M18.6 13.4c.5-1 1.4-1.7 2.6-1.9", EDGE, 1.3)],
  // The film.
  play: [64, `<circle cx="32" cy="32" r="25" fill="${EDGE}"/><circle cx="32" cy="32" r="23" fill="${INK}"/><path d="M27 22.6c0-1.2 1.3-2 2.4-1.3l13.4 8.9c1 .7 1 2.1 0 2.8L29.4 42c-1 .7-2.4 0-2.4-1.3Z" fill="${EDGE}"/>`],
};

const browser = await chromium.launch();
for (const scale of [1, 2]) {
  const page = await browser.newPage({ deviceScaleFactor: scale });
  for (const [name, [size, body]] of Object.entries(DRAWN)) {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(`<style>*{margin:0}svg{display:block;filter:drop-shadow(0 1px 1.2px #161a1759)}</style><svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">${body}</svg>`);
    writeFileSync(new URL(`../../public/art/cursors/${name}${scale > 1 ? "@2x" : ""}.png`, import.meta.url), await page.screenshot({ omitBackground: true }));
  }
}
await browser.close();
