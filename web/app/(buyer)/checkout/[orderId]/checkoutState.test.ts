import { describe, expect, it } from "vitest";
import type { FundingOption, Order } from "@/graphql/checkout";
import { checkoutReducer, type CheckoutState } from "./checkoutState";

const order: Order = {
  id: "ord_1",
  merchantReference: "INV-7",
  amount: { amountMinor: "2500", currency: "USD" },
  status: "CREATED",
  intent: "CAPTURE",
};
const wallet: FundingOption = {
  kind: "WALLET",
  walletId: "w_1",
  available: { amountMinor: "5000", currency: "USD" },
  enabled: true,
  disabledReason: null,
};
const card: FundingOption = { kind: "CARD", walletId: null, available: null, enabled: false, disabledReason: "Later" };

const ready = (): CheckoutState => checkoutReducer({ kind: "loading" }, { type: "loaded", order, options: [card, wallet] });

describe("checkoutReducer", () => {
  it("preselects the first enabled funding option", () => {
    expect(ready()).toMatchObject({ kind: "ready", selected: "WALLET" });
  });

  it("shows an already completed order as paid", () => {
    const state = checkoutReducer({ kind: "loading" }, { type: "loaded", order: { ...order, status: "COMPLETED" }, options: [] });
    expect(state).toEqual({ kind: "paid", order: { ...order, status: "COMPLETED" }, payment: null });
  });

  it("ignores selecting a disabled option", () => {
    expect(checkoutReducer(ready(), { type: "select", kind: "CARD" })).toMatchObject({ selected: "WALLET" });
  });

  it("does not submit without an enabled option", () => {
    const state = checkoutReducer({ kind: "loading" }, { type: "loaded", order, options: [card] });
    expect(checkoutReducer(state, { type: "submit" })).toBe(state);
  });

  it("does not submit an order that is not payable", () => {
    const state = checkoutReducer({ kind: "loading" }, { type: "loaded", order: { ...order, status: "VOIDED" }, options: [wallet] });
    expect(checkoutReducer(state, { type: "submit" })).toBe(state);
  });

  it("moves to paid on approval", () => {
    const paying = checkoutReducer(ready(), { type: "submit" });
    expect(paying.kind).toBe("paying");
    const payment = { id: "pay_1", fundingKind: "WALLET" as const, amount: order.amount };
    const paid = checkoutReducer(paying, { type: "approved", order: { ...order, status: "COMPLETED" }, payment });
    expect(paid).toMatchObject({ kind: "paid", payment });
  });

  it("returns to ready with the error on rejection", () => {
    const paying = checkoutReducer(ready(), { type: "submit" });
    const error = { code: "INSUFFICIENT_FUNDS", message: "Not enough balance" };
    expect(checkoutReducer(paying, { type: "rejected", error })).toMatchObject({ kind: "ready", error, selected: "WALLET" });
  });

  it("treats a rejection for an order already paid as paid", () => {
    const paying = checkoutReducer(ready(), { type: "submit" });
    const error = { code: "NOT_PAYABLE", message: "Already paid" };
    const state = checkoutReducer(paying, { type: "rejected", error, order: { ...order, status: "COMPLETED" } });
    expect(state.kind).toBe("paid");
  });
});
