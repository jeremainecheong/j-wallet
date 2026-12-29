import { writeFile } from "node:fs/promises";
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

  it("carries a hundred lines over several", async () => {
    const lines = Array.from({ length: 100 }, (_, i) => ({ ...sample.lines[0], name: i % 7 ? `Plant number ${i}` : `Plant number ${i} with a name so long that it has to run over more than one line of the page` }));
    const pdf = await invoicePdf({ ...sample, lines, mark: "Paid" });
    expect(pages(pdf)).toBeGreaterThan(3);
    if (process.env.PDF_OUT) await writeFile(`${process.env.PDF_OUT}/many.pdf`, pdf);
  });

  it("knows which names its font can write", () => {
    expect(printable({ ...sample, customer: { ...sample.customer, name: "Zoë Müller, Šárka, Иван, Nguyễn" } })).toBe(true);
    expect(printable({ ...sample, customer: { ...sample.customer, name: "山田" } })).toBe(false);
  });
});
