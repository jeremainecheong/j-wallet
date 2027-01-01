import { readFileSync } from "node:fs";
import { writeFile } from "node:fs/promises";
import PDFDocument from "pdfkit";
import { describe, expect, it } from "vitest";
import { invoicePdf, printable } from "./pdf";
import { sample } from "./sample";

const pages = (pdf: Buffer) => pdf.toString("latin1").match(/\/Type \/Page\b/g)?.length;

describe("the PDF", () => {
  it("fits a short invoice on one page", async () => {
    const pdf = await invoicePdf(sample);
    expect(pdf.subarray(0, 5).toString()).toBe("%PDF-");
    expect(pages(pdf)).toBe(1);
    if (process.env.PDF_OUT) await writeFile(`${process.env.PDF_OUT}/one.pdf`, pdf);
  });

  it("stamps how it ended, and carries the shop's mark or its letter", async () => {
    for (const [name, mark] of [["Ash & Comb Barbers", "Paid"], ["Northside Books", "Accepted"], ["Pearl & Pine Tea", "Cancelled"], ["Plum Harbor Ceramics", "Declined"], ["Reed Bakes", "Expired"], ["Ơi Phở", null]] as const) {
      const pdf = await invoicePdf({ ...sample, quote: mark === "Accepted", shop: { ...sample.shop, name }, mark });
      expect(pages(pdf)).toBe(1);
      if (process.env.PDF_OUT) await writeFile(`${process.env.PDF_OUT}/shop-${name.slice(0, 4).trim()}.pdf`, pdf);
    }
  });

  it("carries a hundred lines over several", async () => {
    const lines = Array.from({ length: 100 }, (_, i) => ({ ...sample.lines[0], name: i % 7 ? `Plant number ${i}` : `Plant number ${i} with a name so long that it has to run over more than one line of the page` }));
    const pdf = await invoicePdf({ ...sample, lines, mark: "Paid" });
    expect(pages(pdf)).toBeGreaterThan(3);
    if (process.env.PDF_OUT) await writeFile(`${process.env.PDF_OUT}/many.pdf`, pdf);
  });

  it("knows which names its font can write", () => {
    const named = (name: string) => printable({ ...sample, customer: { ...sample.customer, name } });
    expect(named("Zoë Müller, Šárka, Nguyễn, “O’Neill” – 5 €")).toBe(true);
    expect(["山田", "Иван", "Νίκος", "Ana 🌱"].filter(named)).toEqual([]);
    for (const weight of ["regular", "semibold"]) {
      const doc = new PDFDocument({ font: readFileSync(`lib/invoices/fonts/hanken-grotesk-${weight}.ttf`) as unknown as string });
      const { font } = (doc as unknown as { _font: { font: { hasGlyphForCodePoint: (point: number) => boolean } } })._font;
      const points = Array.from({ length: 0xffff - 31 }, (_, i) => i + 32);
      expect(points.filter((point) => named(String.fromCharCode(point)) && !font.hasGlyphForCodePoint(point))).toEqual([]);
    }
  });
});
