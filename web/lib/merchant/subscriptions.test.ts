import { describe, expect, it } from "vitest";
import { countsText, nextStep, subscriberMark, termsText, whyLeft, type Subscriber } from "./subscriptions";

const sub = (over: Partial<Subscriber> = {}): Subscriber => ({
  id: "s", plan: "p", plan_name: "Coffee pass", next_plan: null, next_plan_name: null, customer: "b", customer_email: null, status: "active", amount: 2400, currency: "usd", period_unit: "month",
  period_count: 1, pay_with: "balance", current_period_start: 1, current_period_end: 2, cancel_at_period_end: false, pause_at_period_end: false,
  resumes_at: null, stopped_by: null, canceled_at: null, cancel_reason: null, failure_code: null, next_try_at: null, includes: null, created: 1, ...over,
});

describe("a shop's subscribers", () => {
  it("says the terms and only the counts there are", () => {
    expect(termsText({ amount: 1500, currency: "usd", period_unit: "week", period_count: 2 })).toBe("$15.00 every 2 weeks");
    expect(countsText({ active: 12, trialing: 0, past_due: 1, paused: 0 })).toBe("12 paying, 1 overdue");
    expect(countsText({ active: 0, trialing: 0, past_due: 0, paused: 0 })).toBe("Nobody yet");
  });

  it("names the next thing to happen", () => {
    expect(nextStep(sub())).toEqual({ label: "Renews", at: 2 });
    expect(nextStep(sub({ cancel_at_period_end: true }))).toEqual({ label: "Ends", at: 2 });
    expect(nextStep(sub({ next_plan_name: "Large pass" }))).toEqual({ label: "Switches to Large pass", at: 2 });
    expect(nextStep(sub({ status: "past_due", next_try_at: 9 }))).toEqual({ label: "Next try", at: 9 });
    expect(nextStep(sub({ status: "past_due" }))).toEqual({ label: "Waits for the customer", at: null });
    expect(subscriberMark(sub({ cancel_at_period_end: true })).label).toBe("Leaving");
  });

  it("says who ended it", () => {
    expect(whyLeft(sub({ cancel_reason: "requested", stopped_by: "customer" }))).toBe("They ended it.");
    expect(whyLeft(sub({ cancel_reason: "requested", stopped_by: "shop" }))).toBe("You ended it.");
    expect(whyLeft(sub({ cancel_reason: "disputed", stopped_by: "jwallet" }))).toMatch(/disputed/);
  });
});
