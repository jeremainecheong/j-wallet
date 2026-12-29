import { describe, expect, it } from "vitest";
import type { Offer, Plan, Subscription } from "@/graphql/subscriptions";
import { dayText, everyText, mark, moreText, nextText, offerText, planPrice, standing, switchText } from "./subscriptions";

const now = new Date("2026-12-29T12:00:00Z");
const usd = (amountMinor: string) => ({ amountMinor, currency: "USD" });
const plan: Plan = { id: "p", code: "abcdefgh23", name: "Coffee pass", description: null, price: usd("2400"), periodUnit: "MONTH", periodCount: 1, trialDays: 7, includes: null, includesCount: 0, includesEvery: null };
const sub = (over: Partial<Subscription> = {}): Subscription => ({
  id: "s", plan, merchantName: "Fern & Field", status: "ACTIVE", payWith: "WALLET", cardId: null, ends: false, pauses: false, stoppedBy: null,
  cancelReason: null, failureCode: null, paymentUnderWay: false, periodEnd: "2027-01-12T12:00:00Z", createdAt: "2026-12-12T12:00:00Z",
  resumesAt: null, canceledAt: null, nextTryAt: null, retryUntil: null, usesLeft: 0, moreAt: null, nextPlan: null, ...over,
});

describe("prices and periods", () => {
  it("says how often in plain words", () => {
    expect(everyText({ unit: "MONTH", count: 1 })).toBe("a month");
    expect(everyText({ unit: "WEEK", count: 2 })).toBe("every 2 weeks");
    expect(planPrice({ ...plan, periodUnit: "YEAR" })).toBe("$24.00 a year");
  });

  it("names the year only when it is another one", () => {
    expect(dayText("2026-12-31T12:00:00Z", now, "UTC")).toBe("December 31");
    expect(dayText("2027-01-12T12:00:00Z", now, "UTC")).toBe("January 12, 2027");
  });
});

describe("what it includes", () => {
  const daily = { ...plan, includes: "coffee", includesCount: 1, includesEvery: "DAY" as const };

  it("says in the wallet what is waiting, until it is used", () => {
    expect(nextText(sub({ plan: daily, usesLeft: 1 }), now)).toBe("1 coffee left today");
    expect(nextText(sub({ plan: daily, usesLeft: 0 }), now)).toMatch(/^Renews/);
    expect(nextText(sub({ plan: daily, status: "PAST_DUE" }), now)).toBe("The payment did not go through");
  });

  it("says when there is more", () => {
    expect(moreText(sub({ plan: daily, moreAt: "2026-12-30T05:00:00Z" }), now)).toBe("There is more tomorrow.");
    expect(moreText(sub({ plan: { ...daily, includesEvery: "PERIOD" }, moreAt: "2027-01-12T12:00:00Z" }), now)).toBe("There is more from January 12, 2027.");
    expect(moreText(sub({ plan: daily, moreAt: null }), now)).toBe("That was the last one.");
  });
});

describe("switching plans", () => {
  const large = { ...plan, id: "l", name: "Large pass", price: usd("5000") };
  const laterAt = "2027-01-12T12:00:00Z";
  const today = { dueToday: usd("3800"), credit: usd("1200"), nextChargeAt: "2027-01-29T12:00:00Z" };

  it("says what follows today's payment, or when the new one begins", () => {
    expect(switchText(sub(), { plan: large, now: today, laterAt }, "NOW", now)).toBe("Starts today and is paid until January 29, 2027. Then $50.00 a month, until you end it.");
    expect(switchText(sub(), { plan: large, now: today, laterAt }, "PERIOD_END", now)).toBe(
      "Nothing to pay today. You keep Coffee pass until January 12, 2027, which is paid for. Then Large pass begins, at $50.00 a month. You can change your mind until then.",
    );
    expect(switchText(sub({ status: "TRIALING" }), { plan: large, now: { ...today, dueToday: usd("0"), credit: usd("0") }, laterAt }, "NOW", now)).toMatch(/^Nothing to pay today. Large pass is free until/);
  });

  it("keeps saying so until it happens", () => {
    const moving = sub({ nextPlan: large });
    expect(standing(moving, now)).toBe("Coffee pass until January 12, 2027. Then Large pass begins, at $50.00 a month.");
    expect(mark(moving).label).toBe("Switching");
    expect(nextText(moving, now)).toBe("Switches January 12, 2027");
  });
});

describe("the offer", () => {
  const offer: Offer = { plan, merchantName: "Fern & Field", joinable: true, trial: true, dueToday: usd("0"), firstChargeAt: "2027-01-05T12:00:00Z", nextChargeAt: "2027-01-05T12:00:00Z", subscriptionId: null };

  it("says when the free days end and what follows", () => {
    expect(offerText(offer, now)).toBe("Free until January 5, 2027. Then $24.00 a month, until you end it.");
  });

  it("says what is due today", () => {
    expect(offerText({ ...offer, trial: false, dueToday: usd("2400"), nextChargeAt: "2027-01-29T12:00:00Z" }, now)).toBe(
      "$24.00 today. Then $24.00 a month from January 29, 2027, until you end it.",
    );
  });
});

describe("where it stands", () => {
  it.each([
    [sub(), "Renews on January 12, 2027 for $24.00.", "Active"],
    [sub({ status: "TRIALING" }), "Free until January 12, 2027. Then $24.00 a month.", "Free trial"],
    [sub({ ends: true, stoppedBy: "BUYER" }), "Yours until January 12, 2027. Nothing more is charged.", "Ending"],
    [sub({ pauses: true, resumesAt: "2027-02-12T12:00:00Z" }), "Paid until January 12, 2027, then it pauses. It starts again on February 12, 2027.", "Pausing"],
    [sub({ status: "PAUSED", stoppedBy: "SHOP" }), "The shop paused this. Nothing is charged.", "Paused"],
    [
      sub({ status: "PAST_DUE", failureCode: "insufficient_funds", nextTryAt: "2026-12-30T12:00:00Z", retryUntil: "2027-01-14T12:00:00Z" }),
      "The last payment did not go through. There was not enough money. We try again on December 30.",
      "Payment due",
    ],
    [
      sub({ status: "PAST_DUE", failureCode: "insufficient_funds", nextTryAt: "2026-12-01T00:00:00Z", retryUntil: "2027-01-14T12:00:00Z" }),
      "The last payment did not go through. There was not enough money. We are trying again now.",
      "Payment due",
    ],
    [
      sub({ status: "PAST_DUE", failureCode: "expired_card", retryUntil: "2027-01-14T12:00:00Z" }),
      "The last payment did not go through. The card has expired. It ends on January 14, 2027 if it stays unpaid.",
      "Payment due",
    ],
    [
      sub({ status: "CANCELED", canceledAt: "2026-12-20T12:00:00Z", cancelReason: "payment_failed", stoppedBy: "JWALLET" }),
      "Ended on December 20, because the payment did not go through. You owe nothing.",
      "Ended",
    ],
  ])("is one plain sentence or two", (given, sentence, label) => {
    expect(standing(given, now)).toBe(sentence);
    expect(mark(given).label).toBe(label);
  });

  it("is short in a list", () => {
    expect(nextText(sub(), now)).toBe("Renews January 12, 2027");
    expect(nextText(sub({ ends: true }), now)).toBe("Ends January 12, 2027");
  });
});
