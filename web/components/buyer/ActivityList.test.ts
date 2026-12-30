import { describe as suite, expect, it } from "vitest";
import type { ActivityEntry } from "@/graphql/wallet";
import { describe, signedAmount } from "./ActivityList";

const entry = (over: Partial<ActivityEntry>): ActivityEntry => ({
  id: "1",
  kind: "OTHER",
  amount: { amountMinor: "1000", currency: "USD" },
  createdAt: "2026-12-06T10:00:00Z",
  orderId: null,
  orderReference: null,
  merchantName: "Shop",
  counterpartyId: null,
  counterpartyEmail: null,
  cardBrand: null,
  cardLast4: null,
  bankName: null,
  bankLast4: null,
  pending: false,
  reward: null,
  note: null,
  planned: false,
  potName: null, journalId: null,
  ...over,
});

suite("describe", () => {
  it("says when a reward was used, and gives a free one no sign", () => {
    const free = entry({ kind: "ORDER_PAYMENT", orderReference: "Oat flat white", amount: { amountMinor: "0", currency: "USD" }, reward: { amountMinor: "525", currency: "USD" } });
    expect(describe(free).detail).toBe("Oat flat white, reward used");
    expect(signedAmount(free)).toBe("$0.00");
  });

  it("names a transfer by the other buyer's email when there is one", () => {
    const sent = describe(entry({ kind: "TRANSFER_SENT", counterpartyId: "0b0b0b0b-0000-0000-0000-000000000000", counterpartyEmail: "bo@example.com" }));
    expect(sent.detail).toBe("To bo@example.com");
    const got = describe(entry({ kind: "TRANSFER_RECEIVED", counterpartyId: "0b0b0b0b-0000-0000-0000-000000000000" }));
    expect(got.detail).toBe("From 0b0b0b0b…");
    expect(describe(entry({ kind: "TRANSFER_SENT", counterpartyEmail: "bo@example.com", note: "Taxi" }))).toMatchObject({ title: "Taxi", detail: "To bo@example.com" });
  });

  it("names the bank a top-up came from, and went back to", () => {
    const bank = { bankName: "Harbor Bank", bankLast4: "6789" };
    expect(describe(entry({ kind: "BANK_TOP_UP", ...bank })).detail).toBe("Harbor Bank •••• 6789");
    expect(describe(entry({ kind: "TOP_UP_RETURNED", ...bank }))).toMatchObject({ title: "Top-up came back", detail: "Harbor Bank •••• 6789" });
  });

  it("shows a card refund as on its way while pending, then back on the card", () => {
    const card = { kind: "CARD_REFUND" as const, cardBrand: "visa", cardLast4: "4242" };
    expect(describe(entry({ ...card, pending: true }))).toMatchObject({ title: "Refund from Shop", detail: "On its way to Visa •••• 4242", card: true });
    expect(describe(entry(card)).detail).toBe("Back to Visa •••• 4242");
    expect(describe(entry({ kind: "CARD_REFUND" })).detail).toBe("Back to your card");
  });
});
