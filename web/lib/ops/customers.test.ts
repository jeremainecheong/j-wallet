import { describe, expect, it } from "vitest";
import { blockers, describeEvent, eventLink, nameOf, pathOfTarget, whyFound } from "./customers";
import type { TimelineEvent } from "./queries";

const ID = "11111111-1111-4111-8111-111111111111";
const event = (fields: Partial<TimelineEvent>): TimelineEvent => ({
  type: "order", id: ID, at: "2026-12-29T10:00:00Z", amountMinor: "1000", rewardMinor: null, currency: "USD", status: null, reason: null, note: null, actorName: null,
  orderId: null, orderReference: null, merchantId: null, merchantName: null, personId: null, ...fields,
});

describe("customers", () => {
  it("links the audit log's targets that are customers, and nothing else", () => {
    expect(pathOfTarget(`buyer:${ID}`)).toBe(`/customers/buyer/${ID}`);
    expect(pathOfTarget("feature:gift_cards")).toBe("/features/gift_cards");
    for (const target of [null, "", "feature:../x", "dispute:1", "buyer:../../x", `operator:${ID}`]) expect(pathOfTarget(target)).toBeNull();
  });

  it("calls people by whatever we have", () => {
    expect(nameOf({ kind: "buyer", name: "", email: "a@example.com" })).toBe("a@example.com");
    expect(nameOf({ kind: "buyer", name: "", email: "" })).toBe("Buyer without a name");
  });

  it("says why someone was found by a number", () => {
    const record = { type: "refund", id: ID, amount: { amount_minor: "500", currency: "USD" } };
    expect(whyFound({ matched_on: "number", record })?.replace(/\s/g, " ")).toBe("Refund of USD 5.00");
    expect(whyFound({ matched_on: "name", record: null })).toBeNull();
  });

  it("says what a reward covered besides the money that moved", () => {
    const paid = describeEvent(event({ type: "wallet_payment", merchantName: "Fern", orderReference: "Table 4", rewardMinor: "300" }), "buyer");
    expect(paid.detail?.replace(/\s/g, " ")).toBe("Table 4. Their reward covered USD 3.00 more");
    const refund = describeEvent(event({ type: "refund", status: "SUCCEEDED", rewardMinor: "100" }), "merchant");
    expect(refund.detail?.replace(/\s/g, " ")).toBe("Another USD 1.00 went back to the buyer's reward");
  });

  it("puts what is in the way into words", () => {
    expect(blockers([])).toBeNull();
    expect(blockers(["no_connected_account", "payouts_disabled"])).toBe("They have not set up payouts, Stripe has not switched payouts on.");
  });

  it("signs money only when it moved, from the customer's side", () => {
    expect(describeEvent(event({ type: "refund", status: "SUCCEEDED" }), "buyer").sign).toBe("+");
    expect(describeEvent(event({ type: "refund", status: "SUCCEEDED" }), "merchant").sign).toBe("-");
    expect(describeEvent(event({ type: "card_payment", status: "DECLINED", reason: "card_declined", merchantName: "Fern" }), "buyer")).toMatchObject({
      title: "Tried to pay Fern by card", detail: "Card declined", sign: "", status: { label: "Declined" },
    });
  });

  it("follows a dispute to its page and money to the ledger", () => {
    expect(eventLink(event({ type: "dispute" }))?.href).toBe(`/disputes/${ID}`);
    expect(eventLink(event({ type: "payout" }))?.href).toBe(`/ledger?q=${ID}`);
    expect(eventLink(event({ type: "stopped" }))).toBeNull();
  });
});
