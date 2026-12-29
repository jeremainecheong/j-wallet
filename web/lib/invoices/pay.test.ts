import { describe, expect, it } from "vitest";
import { partProblem, payChoices } from "./pay";

const usd = (minor: number) => ({ amountMinor: String(minor), currency: "USD" });
const owed = { remaining: usd(10_000), dueNow: usd(10_000), minimum: usd(50), partPayments: false, paid: usd(0), deposit: null };

describe("what can be paid now", () => {
  it("offers the deposit first, and a part only when the shop allows it", () => {
    expect(payChoices(owed).map((choice) => choice.id)).toEqual(["all"]);
    expect(payChoices({ ...owed, dueNow: usd(2_500), partPayments: true }).map((choice) => choice.id)).toEqual(["due", "all", "part"]);
    expect(payChoices({ ...owed, remaining: usd(99), dueNow: usd(99), partPayments: true }).map((choice) => choice.id)).toEqual(["all"]);
  });

  it("never leaves less than a card can pay", () => {
    expect(partProblem(owed, "99.50")).toBeNull();
    expect(partProblem(owed, "100")).toBeNull();
    expect(partProblem(owed, "99.51")).toBe("Enter between $0.50 and $99.50, or all $100.00.");
    expect(partProblem(owed, "0.49")).toMatch(/between/);
    expect(partProblem(owed, "lots")).toMatch(/like 50/);
  });
});
