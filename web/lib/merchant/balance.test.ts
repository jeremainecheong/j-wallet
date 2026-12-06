import { describe, expect, it } from "vitest";
import type { Balance } from "./api";
import { balanceView, barShares } from "./balance";

const balance = (over: Partial<Balance>): Balance => ({
  object: "balance",
  currency: "usd",
  available: 0,
  pending: 0,
  held: 0,
  reserved: 0,
  total: 0,
  ...over,
});

describe("balanceView", () => {
  it("shows a negative pending as an amount owed", () => {
    const view = balanceView(balance({ pending: -189, held: 2000, total: 1811 }));
    const pending = view.buckets.find((b) => b.key === "pending")!;
    expect(pending.owed).toBe(true);
    expect(pending.amount).toBe(BigInt(189));
    expect(pending.label).toBe("Pending (owed)");
    expect(view.totalOwed).toBe(false);
    expect(view.total).toBe(BigInt(1811));
  });

  it("flags a negative total", () => {
    const view = balanceView(balance({ pending: "-1500", total: "-1500" }));
    expect(view.totalOwed).toBe(true);
    expect(view.total).toBe(BigInt(1500));
  });

  it("keeps positive buckets as they are", () => {
    const view = balanceView(balance({ available: 500, total: 500 }));
    expect(view.buckets.every((b) => !b.owed)).toBe(true);
    expect(view.buckets[0].label).toBe("Available");
  });
});

describe("barShares", () => {
  it("gives owed buckets no share", () => {
    const view = balanceView(balance({ available: 1000, pending: -189, held: 3000, total: 3811 }));
    expect(barShares(view.buckets)).toEqual([25, 0, 75, 0]);
  });

  it("is all zero for an empty balance", () => {
    expect(barShares(balanceView(balance({})).buckets)).toEqual([0, 0, 0, 0]);
  });
});
