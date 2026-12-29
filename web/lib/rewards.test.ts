import { describe, expect, it } from "vitest";
import type { RewardOutcome, RewardProgram, ShopReward } from "@/graphql/rewards";
import { afterReward, claimText, earning, earningText, endsText, offerText, ordinal, outcomeText, readyFirst, roundCost, toSpend, usableWith } from "./rewards";

const usd = (amount: number) => ({ amountMinor: String(amount), currency: "USD" });
const stamps: RewardProgram = { kind: "STAMPS", every: 10, rewardAmount: usd(600), percentBps: null, minPurchase: usd(500), expiryMonths: 6 };
const cashback: RewardProgram = { kind: "CASHBACK", every: null, rewardAmount: null, percentBps: 500, minPurchase: usd(0), expiryMonths: 12 };
const outcome = (over: Partial<RewardOutcome>): RewardOutcome => ({ used: usd(0), earned: usd(0), stampsEarned: 0, stamps: 0, credit: usd(0), ...over });

describe("rewards", () => {
  it("says what a shop offers", () => {
    expect(offerText(stamps)).toBe("Every 10th visit is on us, up to $6");
    expect(offerText(cashback)).toBe("5% back to spend here");
    expect([1, 2, 3, 4, 11, 12, 13, 20].map(ordinal)).toEqual(["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "20th"]);
  });

  it("earns like core: a stamp from the least purchase, a full card on the ninth, cash back rounded down", () => {
    expect(earning(stamps, 3, usd(499))).toBeNull();
    expect(earning(stamps, 3, usd(500))).toEqual({ stamp: true, stamps: 4, credit: usd(0) });
    expect(earning(stamps, 8, usd(500))).toEqual({ stamp: true, stamps: 0, credit: usd(600) });
    expect(earning(cashback, 0, usd(1_999))?.credit).toEqual(usd(99));
    expect(earning(cashback, 0, usd(19))).toBeNull();
    expect(earning(cashback, 0, { amountMinor: "5000", currency: "EUR" })).toBeNull();
  });

  it("tells the buyer about this purchase", () => {
    expect(earningText(stamps, 6, usd(950))).toBe("This is stamp 7 of 9.");
    expect(earningText(stamps, 8, usd(950))).toBe("This fills your card. Your next visit is on us, up to $6.");
    expect(earningText(stamps, 0, usd(300))).toBe("Purchases from $5 earn here.");
    expect(earningText(cashback, 0, usd(2_000))).toBe("You get $1.00 back to spend here.");
    expect(earningText(cashback, 0, usd(0))).toBe("The part your reward covers earns nothing.");
  });

  it("tells the buyer what it did", () => {
    expect(outcomeText(stamps, outcome({ stampsEarned: 1, stamps: 7 }))).toBe("Stamp 7 is yours. 2 more and the next visit is on us.");
    expect(outcomeText(stamps, outcome({ stampsEarned: 1, earned: usd(600), credit: usd(600) }))).toContain("Your card is full");
    expect(outcomeText(cashback, outcome({ earned: usd(100), credit: usd(340) }))).toBe("You got $1.00 back. You have $3.40 to spend here.");
    expect(outcomeText(null, outcome({}))).toBeNull();
  });

  it("takes the reward off, never below nothing", () => {
    expect(afterReward(usd(950), usd(600))).toEqual(usd(350));
    expect(afterReward(usd(500), usd(600))).toEqual(usd(0));
  });

  it("leaves a card something to charge, and gives a split none", () => {
    expect(usableWith("WALLET", usd(600), usd(620))).toEqual(usd(600));
    expect(usableWith("CARD", usd(600), usd(620))).toEqual(usd(570));
    expect(usableWith("CARD", usd(600), usd(2_000))).toEqual(usd(600));
    expect(usableWith("CARD", usd(600), usd(50))).toBeNull();
    expect(usableWith("SPLIT", usd(600), usd(2_000))).toBeNull();
    expect(usableWith("WALLET", usd(0), usd(2_000))).toBeNull();
  });

  it("tells someone without an account what they can keep", () => {
    expect(claimText(stamps, outcome({ stampsEarned: 1 }))).toEqual({ title: "You earned a stamp", body: "Keep it. 8 more and a visit is on them, up to $6." });
    expect(claimText(cashback, outcome({ earned: usd(45) })).title).toBe("$0.45 of that is yours to spend here");
  });

  it("puts shops with something to spend first, then the cards closest to full", () => {
    const shop = (merchantId: string, credit: number, over: Partial<ShopReward> = {}): ShopReward => ({
      merchantId,
      merchantName: merchantId,
      program: stamps,
      stamps: 0,
      credit: usd(credit),
      visits: 1,
      expiresAt: null,
      ...over,
    });
    const shops = [shop("new", 0), shop("half", 0, { stamps: 5 }), shop("nearly", 0, { stamps: 8 }), shop("latest", 300), shop("older", 600)];
    expect(readyFirst(shops).map((s) => s.merchantId)).toEqual(["latest", "older", "nearly", "half", "new"]);
    expect(toSpend(shops)).toEqual({ total: usd(900), shops: 2 });
    expect(toSpend([shop("new", 0)])).toBeNull();
  });

  it("mentions an end only when it is near", () => {
    const now = new Date("2026-12-29T12:00:00Z");
    expect(endsText("2027-06-01T12:00:00Z", now)).toBeNull();
    expect(endsText("2027-01-20T12:00:00Z", now)).toBe("Ends Jan 20 without another visit");
  });

  it("sets what a shop gives against the card fees it saves", () => {
    const rates = { card: { bps: 330, fixed: 30 }, wallet: { bps: 150, fixed: 0 } };
    // A $6 sale: 50c by card, 9c from a balance. Nine paid visits, the tenth free.
    expect(roundCost(stamps, 600, rates)).toEqual({ visits: 10, sales: 6_000, given: 600, saved: 9 * 41 });
    expect(roundCost(cashback, 2_000, rates)).toEqual({ visits: 10, sales: 20_000, given: 1_000, saved: 10 * 66 });
  });
});
