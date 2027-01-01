// An invoice or a quote as it is written down, whoever is reading it: on the page, in the shop's preview and as a PDF.
import { percent } from "@/lib/tax";
import { formatMoney } from "@/lib/money";

export type DocumentLine = { name: string; quantity: string; price: string; amount: string };
export type DocumentPayment = { paidOn: string; method: string; amount: string; refunded: string };

// Amounts are minor units, days are "2027-01-31".
export type InvoiceDocument = {
  quote: boolean;
  // null until it is sent.
  number: string | null;
  // Set when it is over: Paid, Cancelled, and for a quote Accepted, Declined or Expired.
  mark: string | null;
  shop: { name: string; address: string | null; taxNumber: string | null };
  customer: { name: string; email: string | null; address: string | null };
  issuedOn: string | null;
  dueOn: string | null;
  currency: string;
  lines: DocumentLine[];
  taxes: { name: string; percent_ppm: number; amount: string }[];
  taxInclusive: boolean;
  subtotal: string;
  total: string;
  deposit: string | null;
  paid: string;
  remaining: string;
  refunded: string;
  payments: DocumentPayment[];
  note: string | null;
  // Where it is paid or accepted.
  url: string | null;
};

const METHOD: Record<string, string> = {
  balance: "jwallet balance",
  card: "card",
  split: "balance and card",
  gift_card: "gift card",
  cash: "cash",
  bank_transfer: "bank transfer",
  cheque: "cheque",
  other: "another way",
};
export const methodText = (method: string) => METHOD[method.toLowerCase()] ?? method.toLowerCase().replace(/_/g, " ");

// A good ending is stamped in green ink, any other in red.
export const inkOf = (mark: string) => (mark === "Paid" || mark === "Accepted" ? "#33603f" : "#a8322b");
// A long word leans less, so that the stamp keeps off what is printed above it.
export const leanOf = (mark: string) => (mark.length > 6 ? -7 : -14);

// "January 31, 2027". A day has no time zone, so it is read and written in the same one.
export function dayText(day: string, month: "long" | "short" = "long"): string {
  return new Date(`${day}T00:00:00Z`).toLocaleDateString("en-US", { year: "numeric", month, day: "numeric", timeZone: "UTC" });
}

export type SumRow = { label: string; amount: string; strong?: boolean };

// What stands under the lines, top to bottom, so that it adds up on paper.
export function sums(doc: InvoiceDocument): SumRow[] {
  const money = (amountMinor: string) => formatMoney({ amountMinor, currency: doc.currency });
  const rows: SumRow[] = [];
  const taxes = doc.taxes.map((tax) => ({ label: `${tax.name} ${percent(tax.percent_ppm)}`, amount: money(tax.amount) }));
  if (taxes.length > 0 && !doc.taxInclusive) rows.push({ label: "Subtotal", amount: money(doc.subtotal) }, ...taxes);
  rows.push({ label: "Total", amount: money(doc.total), strong: true });
  if (doc.taxInclusive) rows.push(...taxes.map((tax) => ({ ...tax, label: `Includes ${tax.label}` })));
  if (doc.deposit && BigInt(doc.paid) < BigInt(doc.deposit)) rows.push({ label: doc.quote ? "Deposit once accepted" : "Deposit to pay first", amount: money(doc.deposit) });
  for (const payment of doc.payments) rows.push({ label: `Paid ${dayText(payment.paidOn, "short")}, ${methodText(payment.method)}`, amount: money(`-${payment.amount}`) });
  if (doc.payments.length > 0) rows.push({ label: "Left to pay", amount: money(doc.remaining), strong: true });
  if (BigInt(doc.refunded) > BigInt(0)) rows.push({ label: "Refunded", amount: money(doc.refunded) });
  return rows;
}

export const documentTitle = (doc: Pick<InvoiceDocument, "quote" | "number">) => `${doc.quote ? "Quote" : "Invoice"}${doc.number ? ` ${doc.number}` : ""}`;
export const dueLabel = (doc: Pick<InvoiceDocument, "quote">) => (doc.quote ? "Open until" : "Due");

// Price times quantity ("2.5"), rounded to the cent as the invoice itself is. null while either makes no sense yet.
export function lineAmount(price: string, quantity: string): string | null {
  const match = /^(\d{1,6})(?:\.(\d{1,2}))?$/.exec(quantity.trim());
  if (!match || !/^\d+$/.test(price)) return null;
  const hundredths = BigInt(match[1]) * BigInt(100) + BigInt((match[2] ?? "").padEnd(2, "0"));
  return ((BigInt(price) * hundredths + BigInt(50)) / BigInt(100)).toString();
}
