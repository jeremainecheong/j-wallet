import jsQR from "jsqr";
import { expect, it } from "vitest";
import { qrFor, qrSvg } from "./qr";

// Paints the path the way a browser would, then reads it like a phone.
function scan(text: string): string | undefined {
  const { size, path } = qrFor(text);
  const scale = 4;
  const side = size * scale;
  const pixels = new Uint8ClampedArray(side * side * 4).fill(255);
  for (const [, x, y, width] of path.matchAll(/M(\d+) (\d+)h(\d+)v1/g)) {
    for (let py = Number(y) * scale; py < (Number(y) + 1) * scale; py++) {
      for (let px = Number(x) * scale; px < (Number(x) + Number(width)) * scale; px++) pixels.fill(0, (py * side + px) * 4, (py * side + px) * 4 + 3);
    }
  }
  return jsQR(pixels, side, side)?.data;
}

it("draws a code that scans back to the address", () => {
  const url = "https://jwallet.example.com/pay/k7m2xq9rtb";
  expect(scan(url)).toBe(url);
});

it("leaves the white margin scanners need", () => {
  const { size, path } = qrFor("https://jwallet.example.com/pay/k7m2xq9rtb");
  for (const [, x, y, width] of path.matchAll(/M(\d+) (\d+)h(\d+)v1/g)) {
    expect(Math.min(Number(x), Number(y))).toBeGreaterThanOrEqual(4);
    expect(Math.max(Number(x) + Number(width), Number(y) + 1)).toBeLessThanOrEqual(size - 4);
  }
});

it("makes a file that is black on white in any theme", () => {
  expect(qrSvg(qrFor("a"))).toMatch(/^<svg xmlns.*fill="#fff"/);
});
