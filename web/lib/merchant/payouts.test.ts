import { expect, test } from "vitest";
import type { PayoutTransaction } from "./api";
import { lineHref, lineName, netOf, payoutCsv, summaryLines } from "./payouts";

const line = (over: Partial<PayoutTransaction>): PayoutTransaction => ({
  id: "t1",
  type: "payment",
  amount: 10000,
  fee: 290,
  net: 9710,
  currency: "usd",
  order: "9f2c41aa-0000-4000-8000-000000000000",
  merchant_reference: "HM-1",
  source: "p1",
  created: Date.UTC(2026, 11, 28, 9, 5) / 1000,
  ...over,
});

test("the sum leaves out what did not happen, but never sales and fees", () => {
  const nothing = { payments: 0, fees: 0, refunds: 0, rewards: 0, prepaid: 0, disputes: 0, held: 0, carried_over: 0, kept: 0, other: 0, payment_count: 0, transaction_count: 0 };
  expect(summaryLines(nothing).map((l) => l.key)).toEqual(["payments", "fees"]);
  const part = summaryLines({ ...nothing, payments: 10000, fees: -350, kept: -5710 });
  expect(part.map((l) => l.key)).toEqual(["payments", "fees", "kept"]);
  const busy = summaryLines({ ...nothing, payments: 5000, fees: -145, refunds: -500, held: 200, payment_count: 1 });
  expect(busy.map((l) => l.label)).toEqual(["Sales", "jwallet fees", "Refunds", "No longer set aside"]);
  expect(busy[0].note).toBe("1 payment");
});

test("a line is named by its order and leads to what it is about", () => {
  expect(lineName(line({}))).toBe("HM-1");
  expect(lineName(line({ merchant_reference: "" }))).toBe("Order 9f2c41aa…");
  expect(lineName(line({ type: "reserve", merchant_reference: "", order: null }))).toBe("Safety reserve for refunds");
  expect(lineHref(line({ type: "refund" }))).toContain("/dashboard/orders/9f2c41aa");
  expect(lineHref(line({ type: "dispute_fee", source: "d1" }))).toBe("/dashboard/disputes/d1");
  expect(lineHref(line({ type: "payout_returned", order: null, source: "po1" }))).toBe("/dashboard/payouts/po1");
  expect(lineHref(line({ type: "reserve", order: null }))).toBeNull();
});

test("the spreadsheet adds up, and what a stranger typed cannot run in it", () => {
  const lines = [line({}), line({ type: "refund", amount: -2505, fee: 0, net: -2505, merchant_reference: '=HYPERLINK("http://x","a")' })];
  const csv = payoutCsv({ id: "po1" }, lines);
  expect(csv.startsWith("\uFEFFDate (UTC),What,Reference,Amount,Fee,Net,Currency,Order number,Payout number\r\n")).toBe(true);
  const rows = csv.trimEnd().split("\r\n").slice(1);
  expect(rows[0]).toBe("2026-12-28 09:05:00,Sale,HM-1,100.00,-2.90,97.10,USD,9f2c41aa-0000-4000-8000-000000000000,po1");
  expect(rows[1]).toContain(`"'=HYPERLINK(""http://x"",""a"")",-25.05,0.00,-25.05`);
  expect(netOf(lines)).toBe(BigInt(7205));
});
