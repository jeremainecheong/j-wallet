// The invoice as a PDF, laid out on Letter with room to print on A4.
import { readFile } from "node:fs/promises";
import path from "node:path";
import PDFDocument from "pdfkit";
import { formatMoney } from "@/lib/money";
import { qrFor } from "@/lib/qr";
import { dayText, documentTitle, dueLabel, sums, type InvoiceDocument } from "./document";

const LEFT = 54;
const RIGHT = 558;
const WIDTH = RIGHT - LEFT;
const BOTTOM = 712;
const INK = "#161a17";
const GREY = "#59605a";
const RULE = "#e1e5df";
const FIGURES: PDFKit.Mixins.OpenTypeFeatures[] = ["tnum"];

const COLUMNS = { quantity: { x: 332, width: 46 }, price: { x: 384, width: 80 }, amount: { x: 470, width: 88 } };

const font = (weight: string) => readFile(path.join(process.cwd(), "lib/invoices/fonts", `hanken-grotesk-${weight}.ttf`));
let fonts: Promise<[Buffer, Buffer]> | null = null;

export async function invoicePdf(invoice: InvoiceDocument): Promise<Buffer> {
  fonts ??= Promise.all([font("regular"), font("semibold")]);
  const [regular, semibold] = await fonts.catch((error: unknown) => {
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
  doc.registerFont("regular", regular).registerFont("semibold", semibold);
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
  const put = (text: string, x: number, y: number, width: number, { size = 9.5, bold = false, color = INK, align = "left" as "left" | "right", gap = 2.5 } = {}) => {
    doc.font(bold ? "semibold" : "regular").fontSize(size).fillColor(color);
    doc.text(text, x, y, { width, align, lineGap: gap, features: FIGURES });
    return doc.y;
  };
  const height = (text: string, width: number, size = 9.5, bold = false) =>
    doc.font(bold ? "semibold" : "regular").fontSize(size).heightOfString(text, { width, lineGap: 2.5 });
  const rule = (y: number, color = RULE, from = LEFT) => doc.moveTo(from, y).lineTo(RIGHT, y).lineWidth(0.75).strokeColor(color).stroke();

  // Who it is from, and what it is.
  const name = put(invoice.shop.name, LEFT, 54, 270, { size: 15, bold: true });
  const from = [invoice.shop.address, invoice.shop.taxNumber && `Tax number ${invoice.shop.taxNumber}`].filter(Boolean).join("\n");
  const shopEnd = from ? put(from, LEFT, name + 3, 270, { color: GREY }) : name;
  const title = put(invoice.quote ? "Quote" : "Invoice", 340, 50, RIGHT - 340, { size: 22, bold: true, align: "right" });
  const facts = put([invoice.number ?? "Draft", invoice.mark].filter(Boolean).join(" · "), 340, title, RIGHT - 340, { size: 11, color: GREY, align: "right" });
  let y = Math.max(shopEnd, facts) + 26;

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
  put(money(invoice.quote ? invoice.total : invoice.remaining), 400, y + 12, RIGHT - 400, { size: 20, bold: true, align: "right" });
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

// Greek, Japanese and other scripts are not in our font, and a PDF full of empty boxes is worse than none. The page prints them.
export const printable = (invoice: InvoiceDocument) =>
  /^[\n\r\t\u0020-\u024f\u0300-\u036f\u0400-\u04ff\u1e00-\u1eff\u2000-\u206f\u20a0-\u20cf\u2100-\u214f\u2212]*$/.test(
    [invoice.shop.name, invoice.shop.address, invoice.customer.name, invoice.customer.address, invoice.note, ...invoice.lines.map((line) => line.name)].join("\n"),
  );

export function pdfResponse(pdf: Buffer, invoice: InvoiceDocument): Response {
  const name = `${documentTitle(invoice)} ${invoice.shop.name}`.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
  return new Response(new Uint8Array(pdf), {
    headers: { "content-type": "application/pdf", "content-disposition": `inline; filename="${name}.pdf"`, "cache-control": "private, no-store" },
  });
}
