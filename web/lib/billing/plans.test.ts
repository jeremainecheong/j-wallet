import { describe, expect, it } from "vitest";
import { cheapestPlan, invoiceTitle, monthlyCost, moveTo, rateText, salesStep, SALES_STEPS, shortMoney, stepFor, usageByDay } from "./plans";
import type { Plan, Usage } from "./types";

const usd = (amount_minor: number) => ({ amount_minor, currency: "USD" });
const plan = (id: string, price: number, bps: number, included: number | null, over = 0): Plan => ({
  id,
  name: id,
  description: "",
  price: usd(price),
  included_payments: included,
  overage_price: usd(over),
  rates: { card: { bps, fixed: 30 }, wallet: { bps: 100, fixed: 0 } },
  limits: {},
});
const starter = plan("starter", 0, 330, null);
const growth = plan("growth", 4_900, 290, 5_000, 2);
const scale = plan("scale", 14_900, 290, 50_000, 1);

describe("plans", () => {
  it("writes rates and prices the way people say them", () => {
    expect(rateText({ bps: 310, fixed: 30 }, "USD")).toBe("3.1% + 30¢");
    expect(rateText({ bps: 60, fixed: 0 }, "USD")).toBe("0.6%");
    expect(rateText({ bps: 290, fixed: 30 }, "EUR")).toBe("2.9% + €0.30");
    expect(shortMoney(usd(4_900))).toBe("$49");
    expect(shortMoney(usd(4_950))).toBe("$49.50");
  });

  it("adds up the plan, its fees and the payments over what it includes", () => {
    expect(monthlyCost(starter, 100_000, 25)).toBe(3_300 + 750);
    expect(monthlyCost(growth, 1_000_000, 5_010)).toBe(4_900 + 29_000 + 150_300 + 20);
  });

  it("finds the cheapest plan as a shop grows", () => {
    const at = (dollars: number) => cheapestPlan([starter, growth, scale], dollars * 100, dollars / 40)?.id;
    expect([at(1_000), at(30_000), at(500_000)]).toEqual(["starter", "growth", "scale"]);
    expect(cheapestPlan([], 1, 1)).toBeNull();
  });

  it("knows what choosing a plan does", () => {
    const on = (current: Plan, pending: Plan | null = null, status: "free" | "active" = "active") => ({
      plan: current,
      pending_plan: pending,
      status,
    });
    expect(moveTo(growth, on(starter, null, "free"))).toBe("subscribe");
    expect(moveTo(scale, on(growth))).toBe("upgrade");
    expect(moveTo(starter, on(growth))).toBe("downgrade");
    expect(moveTo(growth, on(growth))).toBe("current");
    expect(moveTo(growth, on(growth, starter))).toBe("keep");
    expect(moveTo(starter, on(growth, starter))).toBe("scheduled");
  });

  it("fills in the quiet days, and stops at today", () => {
    const usage = {
      from: "2027-01-01T10:00:00Z",
      to: "2027-02-01T10:00:00Z",
      days: [{ date: "2027-01-02", payments: 3, volume_minor: 900 }],
    } as Usage;
    expect(usageByDay(usage, new Date("2027-01-03T09:00:00Z")).map((d) => d.payments)).toEqual([0, 3]);
    expect(usageByDay(usage, new Date("2028-01-01T00:00:00Z"))).toHaveLength(31);
  });

  it("starts the slider at what the shop sells", () => {
    expect(SALES_STEPS[salesStep(0)]).toBe(1_000);
    expect(SALES_STEPS[salesStep(4_800_000)]).toBe(50_000);
    expect(SALES_STEPS[salesStep(10 ** 12)]).toBe(1_000_000);
    const start = (current: Plan) => SALES_STEPS[stepFor(current, [starter, growth, scale], 4_000)];
    expect([start(starter), start(growth), start(scale)]).toEqual([10_000, 15_000, 500_000]);
  });

  it("names invoices in the shop's words", () => {
    expect(invoiceTitle("1 x J-Wallet Growth (at $49.00 / month)")).toBe("Growth");
    expect(invoiceTitle("Remaining time on J-Wallet Scale")).toBe("Remaining time on Scale");
  });
});
