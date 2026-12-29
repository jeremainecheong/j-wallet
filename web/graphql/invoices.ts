// Paying an invoice and answering a quote, against edge_api's schema.
import type { Money } from "@/lib/money";
import { ORDER_FIELDS, type Order, type UserError } from "./checkout";

const MONEY = `{ amountMinor currency }`;

export type CustomerInvoice = {
  code: string;
  quote: boolean;
  status: "SENT" | "VIEWED" | "PART_PAID" | "PAYING" | "OVERDUE" | "PAID" | "CANCELLED" | "ACCEPTED" | "DECLINED" | "EXPIRED";
  number: string;
  merchantName: string;
  merchantAddress: string | null;
  merchantTaxNumber: string | null;
  customerName: string;
  customerEmail: string | null;
  customerAddress: string | null;
  lines: { name: string; quantity: string; price: Money; amount: Money }[];
  taxes: { name: string; percentPpm: number; amount: Money }[];
  taxInclusive: boolean;
  subtotal: Money;
  total: Money;
  deposit: Money | null;
  partPayments: boolean;
  minimum: Money;
  paid: Money;
  remaining: Money;
  dueNow: Money;
  refunded: Money;
  payments: { amount: Money; refunded: Money; method: string; paidOn: string }[];
  note: string | null;
  issuedOn: string;
  dueOn: string;
  payable: boolean;
  payingOrderId: string | null;
  invoiceCode: string | null;
  answeredBy: string | null;
};

export const INVOICE_QUERY = `
  query Invoice($code: String!) {
    invoice(code: $code) {
      code quote status number merchantName merchantAddress merchantTaxNumber customerName customerEmail customerAddress
      lines { name quantity price ${MONEY} amount ${MONEY} }
      taxes { name percentPpm amount ${MONEY} }
      taxInclusive partPayments note issuedOn dueOn payable payingOrderId invoiceCode answeredBy
      subtotal ${MONEY} total ${MONEY} deposit ${MONEY} minimum ${MONEY} paid ${MONEY} remaining ${MONEY} dueNow ${MONEY} refunded ${MONEY}
      payments { method paidOn amount ${MONEY} refunded ${MONEY} }
    }
  }
`;

export type InvoiceData = { invoice: CustomerInvoice | null };

export const OPEN_INVOICE_ORDER_MUTATION = `
  mutation OpenInvoiceOrder($input: OpenInvoiceOrderInput!) {
    openInvoiceOrder(input: $input) { order { ${ORDER_FIELDS} } errors { code message } }
  }
`;
export type OpenInvoiceOrderData = { openInvoiceOrder: { order: Order | null; errors: UserError[] } };
export type OpenInvoiceOrderVariables = { input: { code: string; amountMinor: string } };

export const ACCEPT_QUOTE_MUTATION = `
  mutation AcceptQuote($input: AcceptQuoteInput!) { acceptQuote(input: $input) { invoice { code } errors { code message } } }
`;
export type AcceptQuoteData = { acceptQuote: { invoice: { code: string } | null; errors: UserError[] } };

export const DECLINE_QUOTE_MUTATION = `
  mutation DeclineQuote($input: DeclineQuoteInput!) { declineQuote(input: $input) { invoice { code } errors { code message } } }
`;
export type DeclineQuoteData = { declineQuote: { invoice: { code: string } | null; errors: UserError[] } };
