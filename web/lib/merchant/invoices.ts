// A shop's invoices and quotes as its dashboard shows them.
import { lineAmount, type InvoiceDocument } from "@/lib/invoices/document";
import { dayText } from "@/lib/invoices/document";
import { restMoney } from "./format";

export type InvoiceStatus =
  | "draft" | "sent" | "viewed" | "part_paid" | "paying" | "overdue" | "paid" | "cancelled" | "accepted" | "declined" | "expired";

export type Invoice = {
  id: string;
  kind: "invoice" | "quote";
  status: InvoiceStatus;
  number: string | null;
  url: string | null;
  customer_name: string;
  customer_email: string | null;
  customer_address: string;
  lines: { name: string; quantity: string; price: number; tax_rate: string | null; amount: number; tax: number }[];
  taxes: { name: string; percent_ppm: number; amount: number }[];
  currency: string;
  subtotal: number;
  tax: number;
  tax_inclusive: boolean;
  total: number;
  deposit: number | null;
  part_payments: boolean;
  note: string;
  issued_on: string | null;
  due_on: string;
  due_days: number | null;
  remind: boolean;
  amount_paid: number;
  amount_remaining: number;
  amount_due_now: number;
  amount_refunded: number;
  payments: { id: string; order: string | null; amount: number; method: string; paid_at: string; amount_refunded: number }[];
  created: number;
  sent_at: number | null;
  viewed_at: number | null;
  paid_at: number | null;
  cancelled_at: number | null;
  answered_at: number | null;
  reminded_at: number | null;
  next_reminder_at: number | null;
  reminders: number;
  answered_by: string | null;
  quote: string | null;
  invoice: string | null;
};

export type InvoiceSettings = { address: string; note: string; due_days: number; remind: boolean; /** The date where the shop is. */ today: string };
type Sum = { count: number; amount: number; currency: string };
export type InvoiceSummary = { unpaid: Sum; overdue: Sum; collected: Sum };

// tone picks the colour in StatusBadge.
const STATUS: Record<InvoiceStatus, { label: string; tone: string }> = {
  draft: { label: "Draft", tone: "off" },
  sent: { label: "Sent", tone: "created" },
  viewed: { label: "Seen", tone: "created" },
  part_paid: { label: "Part paid", tone: "in_transit" },
  paying: { label: "Being paid", tone: "in_transit" },
  overdue: { label: "Overdue", tone: "failed" },
  paid: { label: "Paid", tone: "paid" },
  cancelled: { label: "Cancelled", tone: "off" },
  accepted: { label: "Accepted", tone: "completed" },
  declined: { label: "Declined", tone: "off" },
  expired: { label: "Expired", tone: "off" },
};
export const invoiceStatus = (status: InvoiceStatus) => STATUS[status];

// The tabs over the list. id is what the API calls it.
export const INVOICE_TABS = {
  invoice: [["all", "All"], ["unpaid", "Unpaid"], ["overdue", "Overdue"], ["paid", "Paid"], ["draft", "Drafts"], ["cancelled", "Cancelled"]],
  quote: [["all", "All"], ["unpaid", "Waiting"], ["paid", "Accepted"], ["overdue", "Expired"], ["draft", "Drafts"], ["cancelled", "Cancelled"]],
} as const;

export const isOver = (invoice: Pick<Invoice, "status">) => ["paid", "cancelled", "accepted", "declined", "expired"].includes(invoice.status);
export const noun = (invoice: Pick<Invoice, "kind">) => (invoice.kind === "quote" ? "quote" : "invoice");

// The one date that matters now, for a row in the list.
export function dateLine(invoice: Invoice): string {
  const day = dayText(invoice.due_on, "short");
  if (invoice.kind === "quote") return invoice.status === "expired" ? `Expired ${day}` : `Open until ${day}`;
  return invoice.status === "overdue" ? `Was due ${day}` : `Due ${day}`;
}

export function rowNote(invoice: Invoice): string | undefined {
  if (invoice.amount_refunded > 0) return `${restMoney(invoice.amount_refunded, invoice.currency)} refunded`;
  if (invoice.amount_paid > 0 && invoice.amount_remaining > 0) return `${restMoney(invoice.amount_remaining, invoice.currency)} left`;
  return undefined;
}

export function shopDocument(invoice: Invoice, shop: InvoiceDocument["shop"], origin: string): InvoiceDocument {
  return {
    quote: invoice.kind === "quote",
    number: invoice.number,
    mark: isOver(invoice) ? invoiceStatus(invoice.status).label : null,
    shop,
    customer: { name: invoice.customer_name, email: invoice.customer_email, address: invoice.customer_address || null },
    issuedOn: invoice.issued_on,
    dueOn: invoice.due_on,
    currency: invoice.currency.toUpperCase(),
    lines: invoice.lines.map(({ name, quantity, price }) => ({ name, quantity, price: String(price), amount: lineAmount(String(price), quantity) ?? "0" })),
    taxes: invoice.taxes.map((tax) => ({ ...tax, amount: String(tax.amount) })),
    taxInclusive: invoice.tax_inclusive,
    subtotal: String(invoice.subtotal),
    total: String(invoice.total),
    deposit: invoice.deposit ? String(invoice.deposit) : null,
    paid: String(invoice.amount_paid),
    remaining: String(invoice.amount_remaining),
    refunded: String(invoice.amount_refunded),
    payments: invoice.payments.map((payment) => ({ paidOn: payment.paid_at.slice(0, 10), method: payment.method, amount: String(payment.amount), refunded: String(payment.amount_refunded) })),
    note: invoice.note || null,
    url: invoice.url && `${origin}${new URL(invoice.url).pathname}`,
  };
}
