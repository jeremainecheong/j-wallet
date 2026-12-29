import { describe, expect, it } from "vitest";
import { fit, Pdf, textWidth, writable } from "./pdf";

describe("Pdf", () => {
  it("writes a file whose table points at every object", () => {
    const pdf = new Pdf("Statement 咖啡");
    pdf.addPage();
    pdf.text("Café (€5) \\ total", 40, 60);
    pdf.addPage();
    pdf.line(40, 80, 500);
    pdf.text("Page 1", 40, 800, {}, 0);
    const file = pdf.toString();
    expect(file.startsWith("%PDF-1.4")).toBe(true);
    expect([...file].every((char) => char.charCodeAt(0) < 128)).toBe(true);
    const table = Number(/startxref\n(\d+)/.exec(file)![1]);
    expect(file.slice(table, table + 4)).toBe("xref");
    const offsets = [...file.slice(table).matchAll(/^(\d{10}) 00000 n/gm)].map((m) => Number(m[1]));
    offsets.forEach((at, i) => expect(file.slice(at).startsWith(`${i + 1} 0 obj`)).toBe(true));
    expect(offsets).toHaveLength(9);
    for (const [, length, content] of file.matchAll(/\/Length (\d+) >>\nstream\n([\s\S]*?)\nendstream/g)) expect(content.length).toBe(Number(length));
    expect(file).toContain("436166e92028803529205c20746f74616c");
  });

  it("measures and shortens", () => {
    expect(textWidth("$10.00", 10)).toBeCloseTo(30.58, 2);
    expect(fit("Plum Harbor Ceramics", 10, 60)).toMatch(/^Plum Harb?o?…$/);
    expect(fit("Fern", 10, 60)).toBe("Fern");
    expect([writable("Café – 5’"), writable("咖啡"), writable("why?")]).toEqual([true, false, true]);
  });
});
