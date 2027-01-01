// A small PDF writer: A4 pages of text and lines in Helvetica, which every PDF reader already has, with our own letters and logo
// drawn as shapes. Enough for a statement, and nothing to download first. y counts down from the top of the page, in points.
import { EM, KERNS, LETTERS, LOGO } from "./letters";

export const PAGE = { width: 595.28, height: 841.89 };

// How wide Helvetica's characters are, from space to ~, in thousandths of the size. Bold is close enough for headings.
const WIDTHS = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278,
  278, 584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722,
  667, 944, 667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556,
  556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
];
// Punctuation outside Latin-1 that Helvetica has, by its place in the PDF's encoding.
const PUNCTUATION: Record<string, number> = { "€": 128, "‚": 130, "…": 133, "‘": 145, "’": 146, "“": 147, "”": 148, "•": 149, "–": 150, "—": 151, "™": 153 };

const code = (char: string) => {
  const point = char.codePointAt(0)!;
  return PUNCTUATION[char] ?? ((point >= 32 && point < 127) || (point >= 160 && point < 256) ? point : 63);
};
const codes = (text: string) => Array.from(text.normalize("NFC"), code);

// Whether every letter can be written. Names in other scripts cannot.
export const writable = (text: string) => Array.from(text.normalize("NFC")).every((char) => char === "?" || code(char) !== 63);

export const textWidth = (text: string, size: number) => (codes(text).reduce((sum, c) => sum + (WIDTHS[c - 32] ?? 556), 0) * size) / 1000;

export function fit(text: string, size: number, width: number): string {
  if (textWidth(text, size) <= width) return text;
  const chars = Array.from(text);
  while (chars.length > 0 && textWidth(`${chars.join("")}…`, size) > width) chars.pop();
  return `${chars.join("").trimEnd()}…`;
}

const SAGE = "0.271 0.365 0.286";
const TINT = "0.902 0.922 0.89";
const INK = "0.086 0.102 0.09";
// How far a curve's handles reach to make a quarter of a circle.
const ROUND = 0.5523;

type TextStyle = { size?: number; bold?: boolean; gray?: number; align?: "left" | "right" };

export class Pdf {
  private pages: string[][] = [];

  constructor(private title: string) {}

  get pageCount() {
    return this.pages.length;
  }

  addPage() {
    this.pages.push([]);
  }

  // On the page added last, or on page number `page` (from 0).
  text(text: string, x: number, y: number, { size = 9, bold = false, gray = 0, align = "left" }: TextStyle = {}, page = this.pages.length - 1) {
    const left = align === "right" ? x - textWidth(text, size) : x;
    const hex = codes(text).map((c) => c.toString(16).padStart(2, "0")).join("");
    this.pages[page].push(`BT /F${bold ? 2 : 1} ${size} Tf ${gray} g ${left.toFixed(2)} ${(PAGE.height - y).toFixed(2)} Td <${hex}> Tj ET`);
  }

  line(x: number, y: number, to: number, gray = 0.85) {
    const at = (PAGE.height - y).toFixed(2);
    this.pages[this.pages.length - 1].push(`0.6 w ${gray} G ${x.toFixed(2)} ${at} m ${to.toFixed(2)} ${at} l S`);
  }

  // Words in our own letters. The same words lie on them unseen, for whoever selects, searches or listens to the page. Words
  // with a letter that is not in letters.ts stay in Helvetica.
  display(words: string, x: number, y: number, size: number) {
    const chars = Array.from(words);
    if (!chars.every((char) => char in LETTERS)) return this.text(words, x, y, { size, bold: true });
    const scale = size / EM;
    let at = 0;
    chars.forEach((char, i) => {
      const [width, shape] = LETTERS[char];
      if (shape) this.shape(shape, x + at * scale, y, scale, INK);
      at += width + (KERNS[`${char}${chars[i + 1]}`] ?? 0);
    });
    this.unseen(words, x, y, size, at * scale);
  }

  logo(x: number, top: number, width: number) {
    const scale = width / LOGO.width;
    this.shape(LOGO.shape, x, top + LOGO.height * scale, scale, SAGE);
    this.unseen("jwallet", x, top + LOGO.height * scale * 0.8, LOGO.height * scale, width);
  }

  // A pale sheet behind what matters most.
  panel(x: number, top: number, width: number, height: number, radius = 10) {
    const [left, right, high, low] = [x, x + width, PAGE.height - top, PAGE.height - top - height];
    const k = radius * (1 - ROUND);
    const at = (...points: number[]) => points.map((n) => n.toFixed(2)).join(" ");
    this.draw(
      `q ${TINT} rg ${at(left + radius, high)} m ${at(right - radius, high)} l ${at(right - k, high, right, high - k, right, high - radius)} c ${at(right, low + radius)} l ` +
        `${at(right, low + k, right - k, low, right - radius, low)} c ${at(left + radius, low)} l ${at(left + k, low, left, low + k, left, low + radius)} c ${at(left, high - radius)} l ` +
        `${at(left, high - k, left + k, high, left + radius, high)} c f Q`,
    );
  }

  private draw(drawn: string) {
    this.pages[this.pages.length - 1].push(drawn);
  }

  private shape(shape: string, x: number, y: number, scale: number, colour: string) {
    this.draw(`q ${colour} rg ${scale.toFixed(5)} 0 0 ${scale.toFixed(5)} ${x.toFixed(2)} ${(PAGE.height - y).toFixed(2)} cm ${shape} f Q`);
  }

  private unseen(words: string, x: number, y: number, size: number, width: number) {
    const hex = codes(words).map((c) => c.toString(16).padStart(2, "0")).join("");
    const stretch = ((100 * width) / textWidth(words, size)).toFixed(1);
    this.draw(`q BT 3 Tr ${stretch} Tz /F1 ${size.toFixed(2)} Tf ${x.toFixed(2)} ${(PAGE.height - y).toFixed(2)} Td <${hex}> Tj ET Q`);
  }

  // Everything is ASCII, so a character is a byte and offsets are lengths.
  toString(): string {
    const hex = Array.from(new Uint8Array(utf16(this.title)), (b) => b.toString(16).padStart(2, "0")).join("");
    const kids = this.pages.map((_, i) => `${6 + i * 2} 0 R`).join(" ");
    const font = (name: string) => `<< /Type /Font /Subtype /Type1 /BaseFont /${name} /Encoding /WinAnsiEncoding >>`;
    const objects = [
      "<< /Type /Catalog /Pages 2 0 R /ViewerPreferences << /DisplayDocTitle true >> >>",
      `<< /Type /Pages /Kids [${kids}] /Count ${this.pages.length} >>`,
      font("Helvetica"),
      font("Helvetica-Bold"),
      `<< /Title <${hex}> /Producer (jwallet) >>`,
      ...this.pages.flatMap((drawn, i) => {
        const content = drawn.join("\n");
        return [
          `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${PAGE.width} ${PAGE.height}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${7 + i * 2} 0 R >>`,
          `<< /Length ${content.length} >>\nstream\n${content}\nendstream`,
        ];
      }),
    ];
    let out = "%PDF-1.4\n";
    const offsets = objects.map((body, i) => {
      const at = out.length;
      out += `${i + 1} 0 obj\n${body}\nendobj\n`;
      return at;
    });
    const table = out.length;
    out += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n${offsets.map((at) => `${String(at).padStart(10, "0")} 00000 n \n`).join("")}`;
    return `${out}trailer\n<< /Size ${objects.length + 1} /Root 1 0 R /Info 5 0 R >>\nstartxref\n${table}\n%%EOF\n`;
  }
}

// UTF-16, big end first, with its mark: how a PDF writes a title in any script.
function utf16(text: string): number[] {
  return [0xfe, 0xff, ...Array.from({ length: text.length }, (_, i) => text.charCodeAt(i)).flatMap((unit) => [unit >> 8, unit & 255])];
}
