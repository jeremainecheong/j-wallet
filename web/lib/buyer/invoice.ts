import "server-only";
import { cache } from "react";
import { INVOICE_QUERY, type CustomerInvoice, type InvoiceData } from "@/graphql/invoices";
import type { InvoiceDocument } from "@/lib/invoices/document";
import { publicRead } from "./api";

// What a shop sent to this address, read once per page.
export const customerInvoice = cache(async (code: string): Promise<CustomerInvoice | null> => (await publicRead<InvoiceData>(INVOICE_QUERY, { code })).invoice);

const MARK: Partial<Record<CustomerInvoice["status"], string>> = { PAID: "Paid", CANCELLED: "Cancelled", ACCEPTED: "Accepted", DECLINED: "Declined", EXPIRED: "Expired" };

export function customerDocument(invoice: CustomerInvoice, origin: string): InvoiceDocument {
  const { amountMinor: total, currency } = invoice.total;
  return {
    quote: invoice.quote,
    number: invoice.number,
    mark: MARK[invoice.status] ?? null,
    shop: { name: invoice.merchantName, address: invoice.merchantAddress, taxNumber: invoice.merchantTaxNumber },
    customer: { name: invoice.customerName, email: invoice.customerEmail, address: invoice.customerAddress },
    issuedOn: invoice.issuedOn,
    dueOn: invoice.dueOn,
    currency,
    lines: invoice.lines.map((line) => ({ ...line, price: line.price.amountMinor, amount: line.amount.amountMinor })),
    taxes: invoice.taxes.map(({ name, percentPpm, amount }) => ({ name, percent_ppm: percentPpm, amount: amount.amountMinor })),
    taxInclusive: invoice.taxInclusive,
    subtotal: invoice.subtotal.amountMinor,
    total,
    deposit: invoice.deposit?.amountMinor ?? null,
    paid: invoice.paid.amountMinor,
    remaining: invoice.remaining.amountMinor,
    refunded: invoice.refunded.amountMinor,
    payments: invoice.payments.map((payment) => ({ ...payment, amount: payment.amount.amountMinor, refunded: payment.refunded.amountMinor })),
    note: invoice.note,
    url: `${origin}/i/${invoice.code}`,
  };
}
