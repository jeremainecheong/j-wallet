import { minorToDecimal } from "@/lib/ops/format";
import type { PayoutDetail, PayoutSummary, PayoutTransaction } from "./api";
import { shortId } from "./format";
import { payoutLine } from "./words";

export type SummaryLine = { key: string; label: string; note?: string; amount: number | string };

// The sum behind a payout, top to bottom. Sales and fees always show; the rest only when there was any.
export function summaryLines(summary: PayoutSummary): SummaryLine[] {
  const lines: SummaryLine[] = [
    { key: "payments", label: "Sales", note: `${summary.payment_count} ${summary.payment_count === 1 ? "payment" : "payments"}`, amount: summary.payments },
    { key: "fees", label: "jwallet fees", amount: summary.fees },
    { key: "refunds", label: "Refunds", amount: summary.refunds },
    { key: "rewards", label: Number(summary.rewards) < 0 ? "Set aside for rewards" : "Rewards not used", amount: summary.rewards },
    { key: "disputes", label: "Disputes", amount: summary.disputes },
    { key: "held", label: Number(summary.held) < 0 ? "Set aside" : "No longer set aside", amount: summary.held },
    { key: "carried_over", label: "Left over from earlier", amount: summary.carried_over },
    { key: "kept", label: "Kept in your balance", amount: summary.kept },
    { key: "other", label: "Returned from an earlier payout", amount: summary.other },
  ];
  return lines.filter(({ key, amount }) => key === "payments" || key === "fees" || Number(amount) !== 0);
}

// What the owner calls it: their own reference, else the order's number, else what the line is.
export function lineName(line: PayoutTransaction): string {
  return line.merchant_reference || (line.order ? `Order ${shortId(line.order)}` : payoutLine(line.type));
}

export function lineHref(line: PayoutTransaction): string | null {
  if (line.type.startsWith("dispute") && line.source) return `/dashboard/disputes/${line.source}`;
  if (["payout_returned", "carried_over", "payout_fee_returned"].includes(line.type) && line.source) return `/dashboard/payouts/${line.source}`;
  return line.order ? `/dashboard/orders/${line.order}` : null;
}

const HEADINGS = ["Date (UTC)", "What", "Reference", "Amount", "Fee", "Net", "Currency", "Order number", "Payout number"];

// A spreadsheet runs a cell that starts with one of these, and references are typed by anyone. A quote mark makes it text.
const text = (value: string) => (/^[=+\-@\t\r]/.test(value) ? `'${value}` : value);
const cell = (value: string) => (/[",\r\n]/.test(value) ? `"${value.replace(/"/g, '""')}"` : value);

// One row for each line. The Net column adds up to the payout.
export function payoutCsv(payout: Pick<PayoutDetail, "id">, lines: PayoutTransaction[]): string {
  const rows = lines.map((line) => {
    const currency = line.currency.toUpperCase();
    const money = (minor: number | string | bigint) => minorToDecimal(minor, currency);
    return [
      new Date(line.created * 1000).toISOString().slice(0, 19).replace("T", " "),
      payoutLine(line.type),
      text(line.merchant_reference),
      money(line.amount),
      // Taken away, so Amount and Fee add up to Net.
      money(-BigInt(line.fee)),
      money(line.net),
      currency,
      line.order ?? "",
      payout.id,
    ];
  });
  // The mark at the front tells Excel the letters are UTF-8.
  return `\uFEFF${[HEADINGS, ...rows].map((row) => row.map(cell).join(",")).join("\r\n")}\r\n`;
}

export const netOf = (lines: PayoutTransaction[]) => lines.reduce((sum, line) => sum + BigInt(line.net), BigInt(0));
