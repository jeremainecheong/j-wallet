import { csv, csvText } from "@/lib/csv";
import { minorToDecimal } from "@/lib/ops/format";
import { percent } from "@/lib/tax";
import type { Entry, Figures, SalesReport, Statement } from "./types";
import { CHANNELS, METHODS, bucketText, heldText, statement as steps } from "./view";

const FIGURES: [keyof Figures, string][] = [
  ["orders", "Orders"],
  ["sales", "Sales"],
  ["refunds", "Refunds"],
  ["rewards", "Paid with rewards"],
  ["prepaid", "Paid with gift cards"],
  ["fees", "Fees"],
  ["disputes", "Disputes"],
  ["other", "Other"],
  ["kept", "You keep"],
];
const FIRST = { hour: "Hour", day: "Day", week: "Week from", month: "Month" };

// One row for each day (or hour, week or month), and what they add up to.
export function timesCsv(report: SalesReport): string {
  const row = (name: string, figures: Figures) => [
    name,
    ...FIGURES.map(([key]) => (key === "orders" ? String(figures.orders) : minorToDecimal(figures[key], report.currency))),
    report.currency.toUpperCase(),
  ];
  const name = (key: string) => (report.bucket === "hour" ? bucketText("hour", key) : report.bucket === "month" ? key.slice(0, 7) : key);
  return csv([
    [FIRST[report.bucket], ...FIGURES.map(([, label]) => label), "Currency"],
    ...report.times.map((figures) => row(name(figures.key), figures)),
    row("Total", report.totals),
  ]);
}

export function itemsCsv(report: SalesReport): string {
  const money = (amount: number) => minorToDecimal(amount, report.currency);
  return csv([
    ["Item", "Option", "Quantity", "Sales", "Tax in it", "Currency"],
    ...report.items.map((item) => [csvText(item.name || "No name"), csvText(item.detail), String(item.quantity), money(item.amount), money(item.tax), report.currency.toUpperCase()]),
  ]);
}

export function taxesCsv(report: SalesReport): string {
  const money = (amount: number) => minorToDecimal(amount, report.currency);
  return csv([
    ["Tax", "Rate", "Sales with tax", "Tax on them", "Refunds with tax", "Tax refunded", "Tax to pay", "Currency"],
    ...report.taxes.map((tax) => [
      csvText(tax.name || "No tax"),
      tax.name ? percent(tax.percent_ppm) : "",
      ...[tax.sales, tax.tax, tax.refunds, tax.tax_refunded, tax.tax - tax.tax_refunded].map(money),
      report.currency.toUpperCase(),
    ]),
  ]);
}

export function statementCsv(statement: Statement): string {
  const { currency, totals, accounts, from, to } = statement;
  const row = (name: string, amount: number) => [name, minorToDecimal(amount, currency), currency.toUpperCase()];
  return csv([
    ["", "Amount", "Currency"],
    row(`Held at the start of ${from}`, statement.opening),
    ...steps(totals, null).map((line) => row(line.label, line.amount)),
    row("Paid to your bank", totals.payout_fees - totals.payouts),
    ...(totals.payout_fees ? [row("Instant payout fees", -totals.payout_fees)] : []),
    row(`Held at the end of ${to}`, statement.closing),
    ...accounts.map(({ purpose, closing }) => row(`Of which ${heldText(purpose).toLowerCase()}`, closing)),
  ]);
}

export const ENTRY_TYPES: Record<string, string> = {
  payment: "Sale",
  refund: "Refund",
  refund_failed: "Refund that did not arrive",
  dispute: "Dispute",
  dispute_fee: "Dispute fee",
  payout: "Payout to your bank",
  other: "Other",
};

export const ENTRY_HEADINGS = ["Date", "Time", "What", "Amount", "Fee", "Paid with rewards", "Paid with gift cards", "Net", "Currency", "Paid with", "Sold through", "Location", "Reference", "Order number", "Number"];

// A change to the shop's balance, on the shop's own clock.
export function entryRow(entry: Entry, timeZone: string, locations: Map<string, string>): string[] {
  const money = (amount: number) => minorToDecimal(amount, entry.currency);
  // Swedish writes days and times the way spreadsheets read them.
  const [day, time] = new Date(entry.at).toLocaleString("sv-SE", { timeZone }).split(" ");
  return [
    day,
    time,
    ENTRY_TYPES[entry.type] ?? entry.type,
    ...[entry.gross, entry.fee, entry.reward, entry.prepaid, entry.net].map(money),
    entry.currency.toUpperCase(),
    entry.paid_with ? (METHODS[entry.paid_with.toUpperCase()] ?? entry.paid_with) : "",
    CHANNELS[entry.channel] ?? "",
    csvText(entry.location ? (locations.get(entry.location) ?? "") : ""),
    csvText(entry.merchant_reference),
    entry.order ?? "",
    entry.id,
  ];
}
