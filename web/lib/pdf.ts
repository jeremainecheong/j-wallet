// A small PDF writer: A4 pages of text and lines in Helvetica, which every PDF reader already has. Enough for a statement,
// and nothing to download first. y counts down from the top of the page, in points.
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
