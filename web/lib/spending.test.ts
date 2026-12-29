import { describe, expect, it } from "vitest";
import type { SpendingMonth } from "@/graphql/spending";
import { budgetState, comparison, heights } from "./spending";

const usd = (minor: number) => ({ amountMinor: String(minor), currency: "USD" });
const months = [0, 20_000, 15_000, 15_000, 400].map((amount, i): SpendingMonth => ({ month: `2027-0${i + 1}`, amount: usd(amount), purchases: 1, shops: [] }));

describe("spending", () => {
  it("draws months next to the busiest one", () => {
    expect(heights(months)).toEqual([0, 100, 75, 75, 6]);
  });

  it("compares a month with the one before, without judging one that is not over", () => {
    expect([0, 1, 2, 3, 4].map((i) => comparison(months, i))).toEqual([
      null, null, "$50.00 less than February", "The same as March", "$150.00 in all of April",
    ]);
    expect(comparison([months[3], { ...months[4], amount: usd(16_000) }], 1)).toBe("$10.00 more than April");
  });

  it("says what is left of a budget, or how far past it is", () => {
    expect(budgetState({ amount: usd(10_000), spent: usd(8_250) })).toEqual({ share: 82, text: "$17.50 left", over: false });
    expect(budgetState({ amount: usd(10_000), spent: usd(12_000) })).toEqual({ share: 100, text: "$20.00 over", over: true });
  });
});
