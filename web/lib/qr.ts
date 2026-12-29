// QR codes, drawn as one SVG path so they stay sharp at any size, on a screen or a poster.
import { encode } from "uqr";

// Scanners need four modules of white around the code. Medium correction survives a smudge or a crease.
const QUIET = 4;

export type Qr = { size: number; path: string };

export function qrFor(text: string): Qr {
  const { data, size } = encode(text, { ecc: "M", border: QUIET });
  const path = data
    .flatMap((row, y) => {
      // Neighbouring dark modules become one bar, so no hairlines show between them.
      const bars: string[] = [];
      for (let x = 0; x < size; x++) {
        if (!row[x]) continue;
        const start = x;
        while (row[x + 1]) x++;
        bars.push(`M${start} ${y}h${x - start + 1}v1H${start}z`);
      }
      return bars;
    })
    .join("");
  return { size, path };
}

// The code as a file. Always black on white, whatever the theme.
export function qrSvg({ size, path }: Qr): string {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size} ${size}" width="1200" height="1200" shape-rendering="crispEdges"><path fill="#fff" d="M0 0h${size}v${size}H0z"/><path d="${path}"/></svg>`;
}
