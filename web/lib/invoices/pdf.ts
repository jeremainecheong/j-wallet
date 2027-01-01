// The invoice as a PDF, laid out on Letter with room to print on A4.
import { readFile } from "node:fs/promises";
import path from "node:path";
import PDFDocument from "pdfkit";
import { formatMoney } from "@/lib/money";
import { qrFor } from "@/lib/qr";
import { shopLook } from "@/lib/shopLook";
import { MARKS } from "@/lib/shopMarks";
import { dayText, documentTitle, dueLabel, inkOf, leanOf, sums, type InvoiceDocument } from "./document";

const LEFT = 54;
const RIGHT = 558;
const WIDTH = RIGHT - LEFT;
const BOTTOM = 712;
const INK = "#161a17";
const GREY = "#59605a";
const RULE = "#e1e5df";
const FIGURES: PDFKit.Mixins.OpenTypeFeatures[] = ["tnum"];

const COLUMNS = { quantity: { x: 332, width: 46 }, price: { x: 384, width: 80 }, amount: { x: 470, width: 88 } };

// Ours is for the title, the amount that matters and the stamp. It comes from design/type/build.py.
type Face = "regular" | "semibold" | "ours";
const FILES: Record<Face, string> = { regular: "hanken-grotesk-regular.ttf", semibold: "hanken-grotesk-semibold.ttf", ours: "jwallet-display.ttf" };
const font = (face: Face) => readFile(path.join(process.cwd(), "lib/invoices/fonts", FILES[face]));
let fonts: Promise<[Buffer, Buffer, Buffer]> | null = null;

export async function invoicePdf(invoice: InvoiceDocument): Promise<Buffer> {
  fonts ??= Promise.all([font("regular"), font("semibold"), font("ours")]);
  const [regular, semibold, ours] = await fonts.catch((error: unknown) => {
    fonts = null;
    throw error;
  });
  const doc = new PDFDocument({
    size: "LETTER",
    margin: 0,
    bufferPages: true,
    lang: "en-US",
    font: regular as unknown as string,
    info: { Title: `${documentTitle(invoice)}, ${invoice.shop.name}`, Author: invoice.shop.name, Creator: "jwallet", Producer: "jwallet" },
  });
  doc.registerFont("regular", regular).registerFont("semibold", semibold).registerFont("ours", ours);
  const chunks: Buffer[] = [];
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on("data", (chunk: Buffer) => chunks.push(chunk));
    doc.on("end", () => resolve(Buffer.concat(chunks)));
    doc.on("error", reject);
  });
  write(doc, invoice);
  doc.end();
  return done;
}

function write(doc: PDFKit.PDFDocument, invoice: InvoiceDocument) {
  const money = (amountMinor: string) => formatMoney({ amountMinor, currency: invoice.currency });
  // Writes text and answers where it ended.
  const put = (text: string, x: number, y: number, width: number, { size = 9.5, bold = false, face = (bold ? "semibold" : "regular") as Face, color = INK, align = "left" as "left" | "right", gap = 2.5 } = {}) => {
    doc.font(face).fontSize(size).fillColor(color);
    doc.text(text, x, y, { width, align, lineGap: gap, features: FIGURES });
    return doc.y;
  };
  const height = (text: string, width: number, size = 9.5, bold = false) =>
    doc.font(bold ? "semibold" : "regular").fontSize(size).heightOfString(text, { width, lineGap: 2.5 });
  const rule = (y: number, color = RULE, from = LEFT) => doc.moveTo(from, y).lineTo(RIGHT, y).lineWidth(0.75).strokeColor(color).stroke();

  // Who it is from, and what it is.
  shopMark(doc, invoice.shop.name, LEFT, 50, 36);
  const name = put(invoice.shop.name, LEFT, 97, 270, { size: 13, bold: true });
  const from = [invoice.shop.address, invoice.shop.taxNumber && `Tax number ${invoice.shop.taxNumber}`].filter(Boolean).join("\n");
  const shopEnd = from ? put(from, LEFT, name + 1, 270, { color: GREY }) : name;
  const title = put(invoice.quote ? "Quote" : "Invoice", 340, 48, RIGHT - 340, { size: 27, face: "ours", align: "right", gap: 0 });
  const facts = put(invoice.number ?? "Draft", 340, title + 1, RIGHT - 340, { size: 11, color: GREY, align: "right" });
  let y = Math.max(shopEnd, invoice.mark ? stamp(doc, invoice.mark, facts + 6) : facts) + 22;

  // Who it is for, when, and how much.
  rule(y, INK);
  y += 14;
  put(invoice.quote ? "For" : "Bill to", LEFT, y, 200, { size: 8.5, color: GREY });
  const customer = put(invoice.customer.name, LEFT, y + 14, 230, { bold: true, size: 10.5 });
  const about = [invoice.customer.address, invoice.customer.email].filter(Boolean).join("\n");
  const customerEnd = about ? put(about, LEFT, customer, 230, { color: GREY }) : customer;
  const days = [
    ["Date", invoice.issuedOn],
    [dueLabel(invoice), invoice.dueOn],
  ].filter((row): row is [string, string] => Boolean(row[1]));
  days.forEach(([label, day], index) => {
    put(label, 300, y + index * 34, 120, { size: 8.5, color: GREY });
    put(dayText(day), 300, y + 14 + index * 34, 120, { bold: true, size: 10.5 });
  });
  put(invoice.quote || invoice.payments.length === 0 ? "Total" : "Left to pay", 420, y, RIGHT - 420, { size: 8.5, color: GREY, align: "right" });
  put(money(invoice.quote ? invoice.total : invoice.remaining), 400, y + 12, RIGHT - 400, { size: 22, face: "ours", align: "right" });
  y = Math.max(customerEnd, y + 14 + days.length * 34) + 20;

  const head = (at: number) => {
    put("Description", LEFT, at, 200, { size: 8.5, color: GREY });
    put("Quantity", COLUMNS.quantity.x - 10, at, COLUMNS.quantity.width + 10, { size: 8.5, color: GREY, align: "right" });
    put("Price", COLUMNS.price.x, at, COLUMNS.price.width, { size: 8.5, color: GREY, align: "right" });
    put("Amount", COLUMNS.amount.x, at, COLUMNS.amount.width, { size: 8.5, color: GREY, align: "right" });
    rule(at + 16);
    return at + 25;
  };
  const newPage = () => {
    doc.addPage();
    return 54;
  };
  y = head(y);
  for (const line of invoice.lines) {
    const tall = height(line.name, 268, 10);
    if (y + tall > BOTTOM) y = head(newPage());
    put(line.name, LEFT, y, 268, { size: 10 });
    put(line.quantity, COLUMNS.quantity.x, y, COLUMNS.quantity.width, { size: 10, align: "right" });
    put(money(line.price), COLUMNS.price.x, y, COLUMNS.price.width, { size: 10, align: "right" });
    put(money(line.amount), COLUMNS.amount.x, y, COLUMNS.amount.width, { size: 10, align: "right" });
    y += tall + 6;
    rule(y);
    y += 9;
  }

  // The sums stay together, so nobody reads a total on one page and what was paid on the next.
  const rows = sums(invoice);
  const tall = rows.reduce((sum, row) => sum + (row.strong ? 24 : 18), 10);
  if (y + tall > BOTTOM) y = newPage();
  y += 4;
  for (const row of rows) {
    const size = row.strong ? 12 : 10;
    if (row.strong) y += 3;
    put(row.label, 290, y, 180, { size, bold: row.strong, color: row.strong ? INK : GREY });
    put(row.amount, 470, y, 88, { size, bold: row.strong, align: "right" });
    y += row.strong ? 21 : 18;
  }

  const scan = invoice.url && !invoice.mark ? invoice.url : null;
  const noteHeight = invoice.note ? height(invoice.note, 250) + 24 : 0;
  if (y + 20 + Math.max(noteHeight, scan ? 96 : 0) > BOTTOM) y = newPage();
  y += 20;
  if (invoice.note) {
    put(invoice.note, LEFT, y, scan ? 250 : WIDTH, { color: GREY });
  }
  if (scan) {
    const qr = qrFor(scan);
    const side = 88;
    doc.save().translate(RIGHT - side + 8, y - 8).scale(side / qr.size).path(qr.path).fill(INK).restore();
    put(invoice.quote ? "Accept it online" : "Pay online", 330, y, 134, { bold: true, align: "right" });
    const address = scan.replace(/^https?:\/\//, "");
    put("Scan the code, or open", 330, y + 15, 134, { size: 8.5, color: GREY, align: "right" });
    const at = doc.y;
    put(address, 330, at, 134, { size: 8.5, align: "right" });
    doc.link(330, y, RIGHT - 330, side, scan);
  }

  const { count } = doc.bufferedPageRange();
  for (let page = 0; page < count; page++) {
    doc.switchToPage(page);
    put(`${documentTitle(invoice)} · ${invoice.shop.name}`, LEFT, 742, 380, { size: 8, color: GREY });
    if (count > 1) put(`Page ${page + 1} of ${count}`, 440, 742, RIGHT - 440, { size: 8, color: GREY, align: "right" });
  }
}

// The shop's mark, as the page has it (components/brand/ShopMark): its own drawing, or the first letter of its name.
function shopMark(doc: PDFKit.PDFDocument, name: string, x: number, y: number, side: number) {
  const { tile, tileInk, mark } = shopLook(name);
  const edge = () => doc.roundedRect(x, y, side, side, side * 0.28);
  doc.save();
  edge().clip().rect(x, y, side, side).fill(tile);
  if (mark) {
    doc.translate(x, y).scale(side / 100);
    for (const { d, fill = tileInk, line, ends, corners, put } of MARKS[mark]) {
      doc.save();
      if (put) doc.translate(put[0], put[1]).scale(put[2]);
      doc.lineCap(ends ?? "butt").lineJoin(corners ?? "miter").path(d);
      if (line) doc.lineWidth(line).fillAndStroke(fill, fill);
      else doc.fill(fill);
      doc.restore();
    }
  } else {
    const letter = (name.trim() || "?").charAt(0).toUpperCase();
    // Ours lacks the rarer letters.
    doc.font(/[A-Z0-9À-Þ]/.test(letter) ? "ours" : "semibold").fontSize(side * 0.44).fillColor(tileInk);
    doc.text(letter, x, y + side * 0.655, { width: side, align: "center", baseline: "alphabetic", lineBreak: false });
  }
  doc.restore();
  edge().lineWidth(0.5).strokeColor(INK, 0.14).stroke();
  doc.strokeOpacity(1);
}

// How it ended, as a rubber stamp under the number. Answers where it ends.
function stamp(doc: PDFKit.PDFDocument, mark: string, top: number): number {
  const word = mark.toUpperCase();
  const lean = leanOf(mark);
  doc.font("ours").fontSize(24);
  const width = doc.widthOfString(word) + 21;
  const height = 33;
  const tip = (width / 2) * Math.sin((-lean * Math.PI) / 180);
  const x = RIGHT - width;
  const y = top + tip;
  doc.save().rotate(lean, { origin: [x + width / 2, y + height / 2] });
  doc.roundedRect(x, y, width, height, 5.5).lineWidth(2.2).strokeColor(inkOf(mark)).stroke();
  doc.fillColor(inkOf(mark)).text(word, x + 10.5, y + 25, { baseline: "alphabetic", lineBreak: false });
  doc.restore();
  return y + height + tip - 8;
}

// What our font can write: English, and the accents of Europe and Vietnam. Cyrillic, Greek, Japanese and other scripts are not in
// it, and a PDF with a name missing is worse than none. The page prints them.
const WRITES = /^[\n\r\t\u0020-\u007e\u00a0-\u017e\u01a0\u01a1\u01af\u01b0\u0218-\u021b\u0300-\u0304\u0306-\u030c\u0323\u1ea0-\u1ef9\u2013-\u2015\u2018-\u201a\u201c-\u201e\u2020-\u2023\u2025\u2026\u2039\u203a\u20ac\u2116\u2122\u2212]*$/;
export const printable = ({ shop, customer, note, lines, taxes }: InvoiceDocument) =>
  WRITES.test([shop.name, shop.address, shop.taxNumber, customer.name, customer.email, customer.address, note, ...[...lines, ...taxes].map(({ name }) => name)].join("\n"));

export function pdfResponse(pdf: Buffer, invoice: InvoiceDocument): Response {
  const name = `${documentTitle(invoice)} ${invoice.shop.name}`.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
  return new Response(new Uint8Array(pdf), {
    headers: { "content-type": "application/pdf", "content-disposition": `inline; filename="${name}.pdf"`, "cache-control": "private, no-store" },
  });
}
