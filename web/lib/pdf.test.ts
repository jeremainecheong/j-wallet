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

  it("draws our own letters, with the words under them for whoever selects or listens", () => {
    const pdf = new Pdf("Statement");
    pdf.addPage();
    pdf.logo(40, 40, 84);
    pdf.panel(40, 150, 500, 60);
    pdf.display("May 2027", 40, 110, 30);
    const drawn = pdf.toString();
    expect(drawn.match(/ cm .+ f Q/g)).toHaveLength(8);
    expect(drawn).toContain("3 Tr");
    expect(drawn).toContain("<4d61792032303237>");
    expect(drawn).toContain("<6a77616c6c6574>");

    const other = new Pdf("Statement");
    other.addPage();
    other.display("Zoë", 40, 110, 30);
    expect(other.toString()).toMatch(/BT \/F2 30 Tf 0 g 40\.00 \S+ Td <5a6feb> Tj ET/);
  });

  it("measures and shortens", () => {
    expect(textWidth("$10.00", 10)).toBeCloseTo(30.58, 2);
    expect(fit("Plum Harbor Ceramics", 10, 60)).toMatch(/^Plum Harb?o?…$/);
    expect(fit("Fern", 10, 60)).toBe("Fern");
    expect([writable("Café – 5’"), writable("咖啡"), writable("why?")]).toEqual([true, false, true]);
  });
});
