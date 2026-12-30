import { describe, expect, it } from "vitest";
import type { ActivityEntry } from "@/graphql/wallet";
import { activityTime, filterActivity, personLabel, recentPeople, spendWeek } from "./insights";

const NOW = new Date(2026, 11, 29, 15);
let id = 0;
const entry = (kind: ActivityEntry["kind"], amountMinor: string, daysAgo: number, extra: Partial<ActivityEntry> = {}): ActivityEntry => ({
  id: String(id++),
  kind,
  amount: { amountMinor, currency: "USD" },
  createdAt: new Date(2026, 11, 29 - daysAgo, 12).toISOString(),
  orderId: null,
  orderReference: null,
  merchantName: null,
  counterpartyId: null,
  counterpartyEmail: null,
  cardBrand: null,
  cardLast4: null, bankName: null, bankLast4: null,
  pending: false,
  reward: null,
  note: null,
  planned: false,
  potName: null, journalId: null,
  ...extra,
});

describe("spendWeek", () => {
  const entries = [
    entry("ORDER_PAYMENT", "-450", 0, { merchantName: "Fern" }),
    entry("TRANSFER_SENT", "-9999", 0),
    entry("CARD_PAYMENT", "-6400", 1, { merchantName: "Lume" }),
    entry("REFUND", "300", 2, { merchantName: "Fern" }),
    entry("ORDER_PAYMENT", "-1000", 6, { merchantName: "Fern" }),
    entry("ORDER_PAYMENT", "-7777", 7, { merchantName: "Old" }),
  ];

  it("adds up shop payments by day, today last, and leaves everything else out", () => {
    const week = spendWeek(entries, false, NOW);
    expect(week.days.map((d) => Number(d.spentMinor))).toEqual([1000, 0, 0, 0, 0, 6400, 450]);
    expect(week.totalMinor).toBe(BigInt(7850));
    expect(week.topShop).toBe("Lume");
    expect(week.days.at(-1)?.long).toBe("Today");
  });

  it("says when the list was cut off inside the week", () => {
    expect(spendWeek(entries, true, NOW).complete).toBe(true);
    expect(spendWeek(entries.slice(0, 3), true, NOW).complete).toBe(false);
    expect(spendWeek(entries.slice(0, 3), false, NOW).complete).toBe(true);
    expect(spendWeek([], false, NOW)).toMatchObject({ topShop: null, complete: true });
  });
});

describe("recentPeople", () => {
  it("lists people this buyer paid, once each and newest first", () => {
    const list = [
      entry("TRANSFER_SENT", "-1", 0, { counterpartyEmail: "maya@example.com" }),
      entry("TRANSFER_SENT", "-1", 1, { counterpartyId: "guest" }),
      entry("TRANSFER_SENT", "-1", 1, { counterpartyEmail: "theo@example.com" }),
      entry("TRANSFER_SENT", "-1", 2, { counterpartyEmail: "maya@example.com" }),
    ];
    expect(recentPeople(list)).toEqual(["maya@example.com", "theo@example.com"]);
    expect(recentPeople(list, 1)).toEqual(["maya@example.com"]);
  });

  it("never offers someone who only sent money in", () => {
    expect(recentPeople([entry("TRANSFER_RECEIVED", "1", 0, { counterpartyEmail: "maya@examp1e.com" })])).toEqual([]);
  });

  it("shows the whole address when two people share a name", () => {
    const people = ["maya@example.com", "Maya@other.example", "theo@example.com"];
    expect(people.map((p) => personLabel(p, people))).toEqual(["maya@example.com", "Maya@other.example", "theo"]);
  });
});

describe("filterActivity", () => {
  const list = [
    entry("ORDER_PAYMENT", "-1890", 0, { merchantName: "Northside Books", orderReference: "Order #1003" }),
    entry("TRANSFER_SENT", "-4250", 0, { counterpartyEmail: "theo@example.com" }),
    entry("REFUND", "1890", 0, { merchantName: "Northside Books" }),
  ];
  it("narrows by kind and by every word typed", () => {
    expect(filterActivity(list, "all", "")).toHaveLength(3);
    expect(filterActivity(list, "refunds", "north")).toEqual([list[2]]);
    expect(filterActivity(list, "all", "books 1003")).toEqual([list[0]]);
    expect(filterActivity(list, "all", "42.50")).toEqual([list[1]]);
    expect(filterActivity(list, "people", "books")).toEqual([]);
    expect(filterActivity(list, "all", "", activityTime("month", NOW))).toHaveLength(3);
    expect(filterActivity(list, "all", "", activityTime("last-month", NOW))).toEqual([]);
  });
  it("knows where months and years start", () => {
    expect(activityTime("last-month", new Date(2027, 0, 5))).toEqual({ from: new Date(2026, 11, 1), before: new Date(2027, 0, 1) });
    expect(activityTime("last-year", NOW)).toEqual({ from: new Date(2025, 0, 1), before: new Date(2026, 0, 1) });
    expect(activityTime("any", NOW)).toEqual({ from: null, before: null });
  });
});
