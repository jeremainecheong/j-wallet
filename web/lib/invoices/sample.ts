import type { InvoiceDocument } from "./document";

// For tests.
export const sample: InvoiceDocument = {
  quote: false,
  number: "INV-0042",
  mark: null,
  shop: { name: "Fern & Field", address: "12 Orchard Lane\nPortland, OR 97201", taxNumber: null },
  customer: { name: "Ada Lowe", email: "ada@lowe.example", address: null },
  issuedOn: "2026-12-29",
  dueOn: "2027-01-31",
  currency: "USD",
  lines: [{ name: "Office plants, monthly care", quantity: "2.5", price: "16000", amount: "40000" }],
  taxes: [{ name: "Sales tax", percent_ppm: 82_500, amount: "3300" }],
  taxInclusive: false,
  subtotal: "40000",
  total: "43300",
  deposit: null,
  paid: "10000",
  remaining: "33300",
  refunded: "0",
  payments: [{ paidOn: "2027-01-02", method: "card", amount: "10000", refunded: "0" }],
  note: "Thank you.",
  url: "https://jwallet.example/i/k7m2p9xq4rt8w3hn5cbz",
};
