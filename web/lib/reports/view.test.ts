import { describe, expect, it } from "vitest";
import { itemsCsv, taxesCsv, timesCsv, entryRow, ENTRY_HEADINGS } from "./csv";
import type { Entry, Figures, SalesReport } from "./types";
import { bucketText, change, heat, hourText, points, statement } from "./view";

const figures = (over: Partial<Figures> = {}): Figures => ({ orders: 0, sales: 0, refunds: 0, rewards: 0, fees: 0, disputes: 0, prepaid: 0, other: 0, kept: 0, payouts: 0, payout_fees: 0, ...over });
const report = (over: Partial<SalesReport> = {}): SalesReport => ({
  from: "2026-12-28", to: "2026-12-29", today: "2026-12-29", time_zone: "America/New_York", bucket: "day", currency: "usd", currencies: ["usd"],
  totals: { ...figures({ orders: 3, sales: 3000, refunds: 500, fees: 90, kept: 2410 }), tax: 204, tips: 0, shipping: 0 },
  before: null,
  times: [{ key: "2026-12-28", ...figures({ orders: 3, sales: 3000, refunds: 500, fees: 90, kept: 2410 }) }, { key: "2026-12-29", ...figures() }],
  methods: [], channels: [], locations: [], week: [],
  items: [{ name: "=cmd()", detail: "Large", product: null, quantity: 2, amount: 900, tax: 73 }], item_count: 1,
  taxes: [{ name: "Sales tax", percent_ppm: 88750, sales: 3000, tax: 245, refunds: 500, tax_refunded: 41 }],
  ...over,
});

describe("statement", () => {
  it("goes from the sales down to what is kept, one cost at a time", () => {
    const lines = statement(figures({ sales: 1000, refunds: 200, fees: 50, kept: 750 }), null);
    expect(lines.map((line) => [line.key, line.amount, line.from, line.to])).toEqual([
      ["sales", 1000, 0, 1],
      ["refunds", -200, 0.8, 1],
      ["fees", -50, 0.75, 0.8],
      ["kept", 750, 0, 0.75],
    ]);
  });

  it("shows a cost that came up in either stretch, and stays inside its width when more went back than came in", () => {
    const lines = statement(figures({ sales: 100, refunds: 400, fees: 3, kept: -303 }), figures({ disputes: 1500 }));
    expect(lines.map((line) => line.key)).toEqual(["sales", "refunds", "fees", "disputes", "kept"]);
    expect(lines.find((line) => line.key === "disputes")?.before).toBe(-1500);
    expect(lines.every((line) => line.from >= 0 && line.to <= 1 && line.from <= line.to)).toBe(true);
  });
});

it("says how much changed, without dramatic percentages", () => {
  const say = (now: number, was: number) => change(now, was, "usd", "the month before").join(" ");
  expect([say(1120, 1000), say(920, 1000), say(1001, 1000)]).toEqual(["12% more than the month before", "8% less than the month before", "About the same as the month before"]);
  expect([say(9000, 1000), say(500, 0), say(0, 0)]).toEqual(["Up from $10.00 the month before", "Up from nothing the month before", "Nothing the month before either"]);
});

it("names hours, days, weeks and months", () => {
  expect([0, 9, 12, 23, 24].map(hourText)).toEqual(["12 AM", "9 AM", "12 PM", "11 PM", "12 AM"]);
  expect(bucketText("day", "2026-12-28", true)).toBe("Monday, Dec 28");
  expect(bucketText("week", "2026-12-28", true)).toBe("the week of Dec 28");
  expect(bucketText("month", "2026-12-01")).toBe("Dec 2026");
});

it("shows a day from its first sale to its last, and today up to now by the shop's clock", () => {
  const day = (...sold: number[]) => Array.from({ length: 24 }, (_, hour) => ({ key: String(hour).padStart(2, "0"), ...figures({ sales: sold.includes(hour) ? 100 : 0 }) }));
  const before = { from: "2026-12-22", to: "2026-12-22", totals: report().totals, times: day(6) };
  const now = new Date("2026-12-29T14:30:00Z");
  const keys = (over: Partial<SalesReport>) => points(report({ bucket: "hour", ...over }), now).times.map(({ key }) => key);
  expect(keys({ times: day(8), before })).toEqual(["06", "07", "08", "09"]);
  expect(keys({ times: day(8, 11), to: "2026-12-28" })).toEqual(["08", "09", "10", "11"]);
  expect(keys({ times: day() })).toEqual(["08", "09"]);
  expect(points(report({ bucket: "hour", times: day(8), before }), now).before.map(({ sales }) => sales)).toEqual([100, 0, 0, 0]);
});

it("finds the busiest hour and the hours between the first and the last", () => {
  const found = heat([{ key: "6 11", orders: 9, sales: 900 }, { key: "1 9", orders: 2, sales: 5000 }]);
  expect(found).toMatchObject({ hours: [9, 10, 11], most: 9, busiest: { weekday: 6, hour: 11 } });
  expect(heat([])).toMatchObject({ hours: [], busiest: null });
});

describe("downloads", () => {
  it("adds up its own rows in the last one", () => {
    expect(timesCsv(report()).split("\r\n").slice(0, 4)).toEqual([
      "\uFEFFDay,Orders,Sales,Refunds,Paid with rewards,Paid with gift cards,Fees,Disputes,Other,You keep,Currency",
      "2026-12-28,3,30.00,5.00,0.00,0.00,0.90,0.00,0.00,24.10,USD",
      "2026-12-29,0,0.00,0.00,0.00,0.00,0.00,0.00,0.00,0.00,USD",
      "Total,3,30.00,5.00,0.00,0.00,0.90,0.00,0.00,24.10,USD",
    ]);
  });

  it("never lets a name run as a formula", () => {
    expect(itemsCsv(report())).toContain("'=cmd(),Large,2,9.00,0.73,USD");
    expect(taxesCsv(report())).toContain("Sales tax,8.875%,30.00,2.45,5.00,0.41,2.04,USD");
  });

  it("writes each change on the shop's clock", () => {
    const entry: Entry = { id: "j-1", at: "2026-12-29T03:05:09Z", type: "refund", paid_with: "card", channel: "TILL", location: "l-1", currency: "usd", order: "o-1", merchant_reference: "+1", gross: -500, fee: 0, reward: 0, prepaid: 0, net: -500 };
    const row = entryRow(entry, "America/New_York", new Map([["l-1", "Main Street"]]));
    expect(row).toHaveLength(ENTRY_HEADINGS.length);
    expect(row).toEqual(["2026-12-28", "22:05:09", "Refund", "-5.00", "0.00", "0.00", "0.00", "-5.00", "USD", "Card", "Till", "Main Street", "'+1", "o-1", "j-1"]);
  });
});
