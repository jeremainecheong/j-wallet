import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { bestPlan, cents, feeOn, monthByCard, monthOn, PRICE_LIST, TYPICAL_CARD } from "./pricing";

const [starter, growth] = PRICE_LIST;

describe("the public price list", () => {
  it("says what core charges", () => {
    const yaml = readFileSync(new URL("../../ruby/core/packs/billing/config/plans.yml", import.meta.url), "utf8");
    const charged = yaml
      .split(/^ {2}- code: /m)
      .slice(1)
      .map((block) => {
        const text = (key: string) => block.match(new RegExp(`^ {4}${key}: (.*)$`, "m"))?.[1];
        const pairs = (key: string) => Object.fromEntries([...(text(key) ?? "").matchAll(/(\w+): (\d+)/g)].map(([, name, n]) => [name, Number(n)]));
        const usd = (key: string) => ({ amount_minor: Number(text(key) ?? 0), currency: "USD" });
        return {
          id: block.split("\n")[0],
          name: text("name"),
          description: text("description"),
          price: usd("monthly_price"),
          included_payments: text("included_payments") ? Number(text("included_payments")) : null,
          overage_price: usd("overage_price"),
          rates: { card: pairs("card"), wallet: pairs("wallet") },
          limits: pairs("limits"),
        };
      });
    expect(PRICE_LIST).toEqual(charged);
  });
});

describe("feeOn", () => {
  it("backs the claim on the home page: a $4.50 coffee costs 7 cents from a balance and 43 by card", () => {
    expect(feeOn(450, starter.rates.wallet)).toBe(7);
    expect(feeOn(450, TYPICAL_CARD)).toBe(43);
  });

  it("never takes more than the sale", () => {
    expect(feeOn(20, TYPICAL_CARD)).toBe(20);
  });
});

describe("a month", () => {
  const month = { sales: 1_000_000, average: 800, balanceShare: 0.4 };

  it("adds up card fees, balance fees and the plan", () => {
    expect(monthOn(starter, month)).toBe(48_300);
    expect(monthOn(growth, month)).toBe(48_800);
    expect(monthByCard(month)).toBe(66_500);
  });

  it("charges for payments past the ones included", () => {
    expect(monthOn(growth, { sales: 600_000, average: 100, balanceShare: 1 })).toBe(4_900 + 6_000 + 1_000 * 2);
  });

  it("does not hide that cards alone cost more here than elsewhere", () => {
    const cardsOnly = { ...month, balanceShare: 0 };
    expect(monthOn(bestPlan(cardsOnly), cardsOnly)).toBeGreaterThan(monthByCard(cardsOnly));
  });
});

describe("cents", () => {
  it("writes small amounts the way people say them", () => {
    expect([cents(7), cents(99), cents(216)]).toEqual(["7¢", "99¢", "$2.16"]);
  });
});
