import { describe, expect, it } from "vitest";
import { CODE, discountState, endOfDay, offText, rulesText, tidyCode, totals, type Discount } from "./discounts";

const terms = { kind: "percent" as const, currency: "USD", percent_bps: 1_250, amount: null, min_spend: 0, max_uses: null, once_per_customer: false };

describe("discount codes", () => {
  it("says what a code does", () => {
    expect(offText(terms)).toBe("12.5% off");
    expect(offText({ ...terms, kind: "amount", amount: 500 })).toBe("$5 off");
    expect(rulesText(terms)).toBe("Any order.");
    expect(rulesText({ ...terms, min_spend: 2_050, max_uses: 1_000, once_per_customer: true })).toBe("Orders from $20.50. First 1,000 orders. Once per customer.");
    expect(rulesText({ ...terms, max_uses: 1 })).toBe("Any order. Works once.");
  });

  it("knows a code that ran out from one that ended", () => {
    expect(discountState({ active: true, max_uses: 5, uses: 4 })).toBe("active");
    expect(discountState({ active: true, max_uses: 5, uses: 5 })).toBe("used_up");
    expect(discountState({ active: false, max_uses: 5, uses: 5 })).toBe("ended");
  });

  it("reads a typed code the way the shop meant it", () => {
    expect(tidyCode(" spring 20 ")).toBe("SPRING20");
    expect(CODE.test("AB")).toBe(false);
    expect(CODE.test("SPRING-20")).toBe(true);
  });

  it("adds up codes and ends a day at its last second", () => {
    const made = (uses: number, sales: number, given: number) => ({ uses, sales: { amount_minor: sales, currency: "USD" }, given: { amount_minor: given, currency: "USD" } }) as Discount;
    expect(totals([made(1, 800, 200), made(2, 1_000, 0)])).toEqual({ uses: 3, sales: 1_800, given: 200 });
    expect(new Date(endOfDay("2027-02-28")! * 1000).getDate()).toBe(28);
    expect(new Date((endOfDay("2027-02-28")! + 1) * 1000).getDate()).toBe(1);
    expect(endOfDay("")).toBeNull();
  });
});
