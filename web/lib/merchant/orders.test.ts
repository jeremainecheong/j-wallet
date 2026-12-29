import { describe, expect, it } from "vitest";
import type { Order } from "./api";
import { collectedByDay, inTab, matchesOrder, timeAgo } from "./orders";

const NOW = Date.UTC(2026, 11, 29, 9) / 1000;
const DAY = 86_400;
const order = (daysAgo: number, amount: number, over: Partial<Order> = {}): Order => ({
  id: "9f2c41aa-0000",
  object: "order",
  amount,
  currency: "usd",
  intent: "capture",
  status: "completed",
  merchant_reference: "HM-2041",
  created: NOW - daysAgo * DAY,
  payment: null,
  ...over,
});

describe("collectedByDay", () => {
  it("adds paid orders to their day, today last, and compares with the days before", () => {
    const got = collectedByDay(
      [order(0, 500), order(0, 250), order(2, 100), order(2, 999, { status: "created" }), order(1, 700, { currency: "eur" }), order(4, 400)],
      "usd", 3, NOW, false,
    );
    expect(got.days.map((d) => d.minor)).toEqual([100, 0, 750]);
    expect(got).toMatchObject({ minor: 850, orders: 3, previousMinor: 400, complete: true });
  });

  it("makes no comparison when the list was cut off too early", () => {
    expect(collectedByDay([order(0, 500), order(3, 100)], "usd", 3, NOW, true)).toMatchObject({ previousMinor: null, complete: true });
    expect(collectedByDay([order(0, 500), order(1, 100)], "usd", 3, NOW, true)).toMatchObject({ previousMinor: null, complete: false });
  });
});

describe("matchesOrder", () => {
  it.each([["hm-20", true], ["9f2c", true], ["48.5", true], ["$48.50", true], ["8.50", false], ["", true], ["nope", false]])("%s", (query, found) => {
    expect(matchesOrder(order(0, 4850), query)).toBe(found);
  });
});

it("counts an approved order as still waiting", () => {
  expect(inTab(order(0, 1, { status: "approved" }), "waiting")).toBe(true);
  expect(inTab(order(0, 1, { status: "approved" }), "paid")).toBe(false);
});

it("writes recent times in words and older ones as a date", () => {
  expect([30, 240, 3 * 3600, DAY, 3 * DAY, 20 * DAY].map((age) => timeAgo(NOW - age, NOW))).toEqual([
    "Just now", "4 min ago", "3 h ago", "1 day ago", "3 days ago", "Dec 9",
  ]);
});
