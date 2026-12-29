// What a shop has typed into an invoice, and turning it into what the API takes.
import { lineAmount, type InvoiceDocument } from "@/lib/invoices/document";
import { parseMoney } from "@/lib/money";
import { minorToDecimal } from "@/lib/ops/format";
import type { Invoice, InvoiceSettings } from "./invoices";

export const CURRENCY = "USD";
const MOST = 99_999_999;

export type DraftLine = { key: number; name: string; quantity: string; price: string; taxRate: string };
export type Draft = {
  kind: "invoice" | "quote";
  customerName: string;
  customerEmail: string;
  customerAddress: string;
  lines: DraftLine[];
  dueOn: string;
  dueDays: string;
  askDeposit: boolean;
  deposit: string;
  partPayments: boolean;
  remind: boolean;
  note: string;
};

export type InvoiceBody = {
  kind?: "invoice" | "quote";
  customer_name: string;
  customer_email: string;
  customer_address: string;
  lines: { name: string; quantity: string; price: string; tax_rate: string }[];
  due_on: string;
  due_days?: number;
  deposit: string;
  part_payments: boolean;
  remind: boolean;
  note: string;
};

// What the shop sells already, to start a line from.
export type Offered = { name: string; price: number; tax_rate?: string | null };

// Typing or choosing a product's name brings its price and tax with it, unless the shop has typed its own price.
export function named(line: DraftLine, name: string, products: Offered[]): Partial<DraftLine> {
  const priceOf = (product?: Offered) => product && minorToDecimal(product.price, CURRENCY);
  const chosen = products.find((product) => product.name === name);
  const before = products.find((product) => product.name === line.name);
  if (!chosen || (line.price !== "" && line.price !== priceOf(before))) return { name };
  return { name, price: priceOf(chosen), taxRate: chosen.tax_rate ?? "" };
}

export const blankLine = (key: number): DraftLine => ({ key, name: "", quantity: "1", price: "", taxRate: "" });

export function addDays(day: string, days: number): string {
  return new Date(Date.parse(`${day}T00:00:00Z`) + days * 86_400_000).toISOString().slice(0, 10);
}

export function newDraft(kind: Draft["kind"], settings: InvoiceSettings, today: string): Draft {
  return {
    kind,
    customerName: "",
    customerEmail: "",
    customerAddress: "",
    lines: [blankLine(0)],
    dueOn: addDays(today, kind === "quote" ? 30 : settings.due_days),
    dueDays: String(settings.due_days),
    askDeposit: false,
    deposit: "",
    partPayments: false,
    remind: settings.remind,
    note: settings.note,
  };
}

// today is given for a copy: its old day may be long gone.
export function draftOf(invoice: Invoice, copy?: { settings: InvoiceSettings; today: string }): Draft {
  const decimal = (minor: number) => minorToDecimal(String(minor), CURRENCY);
  return {
    kind: invoice.kind,
    customerName: invoice.customer_name,
    customerEmail: invoice.customer_email ?? "",
    customerAddress: invoice.customer_address,
    lines: invoice.lines.map((line, key) => ({ key, name: line.name, quantity: line.quantity, price: decimal(line.price), taxRate: line.tax_rate ?? "" })),
    dueOn: copy ? newDraft(invoice.kind, copy.settings, copy.today).dueOn : invoice.due_on,
    dueDays: String(invoice.due_days ?? copy?.settings.due_days ?? 14),
    askDeposit: invoice.deposit !== null,
    deposit: invoice.deposit ? decimal(invoice.deposit) : "",
    partPayments: invoice.part_payments,
    remind: invoice.remind,
    note: invoice.note,
  };
}

// "0" is a price: something given for free still belongs on the invoice.
const priceOf = (typed: string) => (/^0+(\.0{0,2})?$/.test(typed.trim()) ? "0" : (parseMoney(typed, CURRENCY)?.amountMinor ?? null));
const untouched = (line: DraftLine) => !line.name.trim() && !line.price.trim();

export type Problem = { field: string; message: string };

// The first thing in the way of sending it, or what to send.
export function toBody(draft: Draft): { body: InvoiceBody } | { problem: Problem } {
  const no = (field: string, message: string) => ({ problem: { field, message } });
  if (!draft.customerName.trim()) return no("customer-name", "Say who it is for.");
  if (draft.customerEmail.trim() && !/^\S+@\S+\.\S+$/.test(draft.customerEmail.trim())) return no("customer-email", "That email address does not look right.");
  const written = draft.lines.filter((line) => !untouched(line));
  if (written.length === 0) return no(`line-${draft.lines[0]?.key ?? 0}-name`, "Add what you are charging for.");
  const lines: InvoiceBody["lines"] = [];
  let listed = 0;
  for (const line of written) {
    if (!line.name.trim()) return no(`line-${line.key}-name`, "Say what this line is for.");
    const price = priceOf(line.price);
    if (price === null) return no(`line-${line.key}-price`, "Enter a price, like 25 or 25.50.");
    const amount = lineAmount(price, line.quantity);
    if (amount === null || Number(line.quantity) === 0) return no(`line-${line.key}-quantity`, "Enter how many, like 3 or 1.5.");
    listed += Number(amount);
    lines.push({ name: line.name.trim(), quantity: line.quantity.trim(), price, tax_rate: line.taxRate });
  }
  if (listed < 50) return no(`line-${written[0].key}-price`, "The total must be at least $0.50.");
  if (listed > MOST) return no(`line-${written[0].key}-price`, "The total must be under $1,000,000.");
  if (!draft.dueOn) return no("due-on", "Choose a date.");
  const deposit = draft.askDeposit ? parseMoney(draft.deposit, CURRENCY) : null;
  if (draft.askDeposit && !deposit) return no("deposit", "Enter the deposit, like 100.");
  const quote = draft.kind === "quote";
  if (quote && (!/^\d{1,3}$/.test(draft.dueDays) || Number(draft.dueDays) > 365)) return no("due-days", "Enter a number of days, from 0 to 365.");
  return {
    body: {
      customer_name: draft.customerName.trim(),
      customer_email: draft.customerEmail.trim(),
      customer_address: draft.customerAddress.trim(),
      lines,
      due_on: draft.dueOn,
      ...(quote ? { due_days: Number(draft.dueDays) } : {}),
      deposit: deposit?.amountMinor ?? "0",
      part_payments: draft.partPayments,
      remind: draft.remind,
      note: draft.note.trim(),
    },
  };
}

// The paper as it will look. saved is the API's answer for exactly this text; until it is there, tax is left out.
export function previewOf(draft: Draft, shop: InvoiceDocument["shop"], saved: Invoice | null): InvoiceDocument {
  const lines = draft.lines
    .filter((line) => !untouched(line))
    .map((line) => {
      const price = priceOf(line.price) ?? "0";
      return { name: line.name || "Untitled", quantity: line.quantity || "1", price, amount: lineAmount(price, line.quantity) ?? "0" };
    });
  const listed = String(lines.reduce((sum, line) => sum + BigInt(line.amount), BigInt(0)));
  return {
    quote: draft.kind === "quote",
    number: null,
    mark: null,
    shop,
    customer: { name: draft.customerName, email: draft.customerEmail || null, address: draft.customerAddress || null },
    issuedOn: null,
    dueOn: draft.dueOn || null,
    currency: CURRENCY,
    lines,
    taxes: saved ? saved.taxes.map((tax) => ({ ...tax, amount: String(tax.amount) })) : [],
    taxInclusive: saved?.tax_inclusive ?? false,
    subtotal: saved ? String(saved.subtotal) : listed,
    total: saved ? String(saved.total) : listed,
    deposit: draft.askDeposit ? (parseMoney(draft.deposit, CURRENCY)?.amountMinor ?? null) : null,
    paid: "0",
    remaining: saved ? String(saved.total) : listed,
    refunded: "0",
    payments: [],
    note: draft.note || null,
    url: null,
  };
}
