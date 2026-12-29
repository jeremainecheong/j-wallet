import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { INSTANT_PAYOUT } from "../pricing";
import { amountProblem, bankWords, instantFee, ordinal, payoutSteps, scheduleWords, whyBlocked, whyNotInstant, worthWatching, type PayoutOptions } from "./payOut";

const options: PayoutOptions = {
  currency: "usd", available: 50_000, payable: 40_000, owed: 10_000, minimum: 100, blocked: null, blocked_until: null,
  instant: { blocked: null, maximum: 30_000, left_today: 10, fee_bps: 150, fee_minimum: 50 },
  bank: null, schedule: { frequency: "daily", weekday: null, day_of_month: null, next_run: null },
};
const money = (minor: number) => `$${(minor / 100).toFixed(2)}`;

describe("the instant fee", () => {
  it("is the one core charges", () => {
    const yaml = readFileSync(new URL("../../../ruby/core/packs/funds/config/instant_payouts.yml", import.meta.url), "utf8");
    expect(yaml).toContain(`fee: { bps: ${INSTANT_PAYOUT.fee_bps}, minimum: ${INSTANT_PAYOUT.fee_minimum} }`);
  });
  it("rounds half a cent up and never goes under the minimum", () => {
    expect([10_000, 10_033, 10_034, 100].map((n) => instantFee(n, options.instant))).toEqual([150, 150, 151, 50]);
  });
});

describe("an amount", () => {
  it("must be there, big enough and covered", () => {
    expect(amountProblem(null, "standard", options, money)).toMatch(/Enter an amount/);
    expect(amountProblem(99, "standard", options, money)).toBe("The smallest payout is $1.00.");
    expect(amountProblem(40_001, "standard", options, money)).toBe("You can pay out up to $400.00.");
    expect(amountProblem(40_000, "standard", options, money)).toBeNull();
    expect(amountProblem(40_000, "instant", options, money)).toBe("Up to $300.00 can go instantly right now.");
  });
});

describe("the words", () => {
  it("explain what is in the way", () => {
    expect(whyBlocked(null)).toBeNull();
    expect(whyNotInstant("bank_new")).toMatch(/standard payout has reached/);
    expect(whyNotInstant("in_progress")).toBe(whyBlocked("in_progress"));
    expect(whyBlocked("something_new")).toBe("Payouts are paused right now.");
  });
  it("say when payouts run and where they go", () => {
    expect(scheduleWords({ frequency: "weekly", weekday: 5, day_of_month: null })).toBe("Every Friday");
    expect(scheduleWords({ frequency: "monthly", weekday: null, day_of_month: 31 })).toBe("The last day of every month");
    expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 23].map(ordinal).join(" ")).toBe("1st 2nd 3rd 4th 11th 12th 13th 21st 22nd 23rd");
    expect(bankWords({ name: "First Bank", last4: "6789" })).toBe("First Bank ending in 6789");
    expect(bankWords(null)).toBe("your bank");
  });
});

describe("the steps of a payout", () => {
  const base = { status: "pending", method: "instant", requested_method: "instant", automatic: false, created: 1, sent_at: null, arrival_date: null, paid_at: null, failed_at: null, released_at: null } as const;
  const states = (p: Parameters<typeof payoutSteps>[0]) => payoutSteps(p).map((s) => `${s.key}:${s.state}`);

  it("go from asked to landed", () => {
    expect(states(base)).toEqual(["made:done", "sent:now", "paid:next"]);
    expect(states({ ...base, status: "in_transit", sent_at: 2, arrival_date: 9 })).toEqual(["made:done", "sent:done", "paid:now"]);
    expect(states({ ...base, status: "paid", sent_at: 2, paid_at: 3 })).toEqual(["made:done", "sent:done", "paid:done"]);
  });
  it("say when the money came back", () => {
    expect(states({ ...base, status: "failed", sent_at: 2, failed_at: 3 })).toEqual(["made:done", "sent:done", "failed:problem", "back:now"]);
    expect(states({ ...base, status: "released", failed_at: 3, released_at: 4 })).toEqual(["made:done", "failed:problem", "back:done"]);
  });
  it("are watched only while something is about to happen", () => {
    expect(worthWatching(base)).toBe(true);
    expect(worthWatching({ status: "in_transit", method: "standard" })).toBe(false);
    expect(worthWatching({ status: "paid", method: "instant" })).toBe(false);
  });
});
