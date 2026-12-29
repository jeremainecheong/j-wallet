import { describe, expect, it } from "vitest";
import type { FundingOption, Order, PaymentAttempt } from "@/graphql/checkout";
import { checkoutReducer, offered, type CheckoutState } from "./checkoutState";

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
const cardOn: FundingOption = { ...card, enabled: true, disabledReason: null };
const attempt = (status: PaymentAttempt["status"], extra: Partial<PaymentAttempt> = {}): PaymentAttempt => ({
  id: "att_1",
  status,
  amount: order.amount,
  clientSecret: null,
  failureMessage: null,
  ...extra,
});

const ready = (): CheckoutState => checkoutReducer({ kind: "loading" }, { type: "loaded", order, options: [card, wallet] });

describe("checkoutReducer", () => {
  it("keeps the refusal on screen when the order is read again, and drops a way to pay that is gone", () => {
    const refused: CheckoutState = { kind: "ready", order, options: [wallet], selected: "WALLET", error: { code: "REWARD_CHANGED", message: "x" } };
    const again = checkoutReducer(refused, { type: "refreshed", order, options: [{ ...wallet, enabled: false }, cardOn] });
    expect(again).toMatchObject({ kind: "ready", selected: "CARD", error: { code: "REWARD_CHANGED" } });
  });

  it("preselects the first enabled funding option", () => {
    expect(ready()).toMatchObject({ kind: "ready", selected: "WALLET" });
  });

  it("shows an already completed order as paid", () => {
    const state = checkoutReducer({ kind: "loading" }, { type: "loaded", order: { ...order, status: "COMPLETED" }, options: [] });
    expect(state).toEqual({ kind: "paid", order: { ...order, status: "COMPLETED" }, payment: null, attempt: null });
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

  describe("card payments", () => {
    const payingByCard = () => {
      const loaded = checkoutReducer({ kind: "loading" }, { type: "loaded", order, options: [wallet, cardOn] });
      return checkoutReducer(checkoutReducer(loaded, { type: "select", kind: "CARD" }), { type: "submit" });
    };
    const approved = { ...order, status: "APPROVED" as const };

    it("follows a pending attempt", () => {
      const state = checkoutReducer(payingByCard(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING") });
      expect(state).toMatchObject({ kind: "processing", attempt: { status: "PENDING" }, slow: false });
    });

    it("is paid once the card is captured", () => {
      const processing = checkoutReducer(payingByCard(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING") });
      const state = checkoutReducer(processing, { type: "attemptUpdated", attempt: attempt("CAPTURED") });
      expect(state).toMatchObject({ kind: "paid", order: { status: "COMPLETED" }, attempt: { status: "CAPTURED" } });
    });

    it("returns to the form with the reason after a decline", () => {
      const processing = checkoutReducer(payingByCard(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING") });
      const declined = attempt("DECLINED", { failureMessage: "Your card has insufficient funds" });
      const state = checkoutReducer(processing, { type: "attemptUpdated", attempt: declined });
      expect(state).toMatchObject({ kind: "ready", order: { status: "CREATED" }, selected: "CARD", error: { code: "DECLINED" } });
      expect(state.kind === "ready" && state.error?.message).toContain("insufficient funds");
    });

    it("keeps waiting on an unknown outcome instead of failing", () => {
      const processing = checkoutReducer(payingByCard(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING") });
      const state = checkoutReducer(processing, { type: "attemptUpdated", attempt: attempt("UNKNOWN") });
      expect(state).toMatchObject({ kind: "processing", attempt: { status: "UNKNOWN" } });
    });

    it("ignores updates for another attempt", () => {
      const processing = checkoutReducer(payingByCard(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING") });
      expect(checkoutReducer(processing, { type: "attemptUpdated", attempt: { ...attempt("CAPTURED"), id: "other" } })).toBe(processing);
    });

    it("resumes an attempt in flight after a reload", () => {
      const state = checkoutReducer({ kind: "loading" }, { type: "loaded", order: approved, options: [cardOn], attempt: attempt("REQUIRES_ACTION") });
      expect(state.kind).toBe("processing");
    });
  });

  describe("balance + card (SPLIT)", () => {
    const usd = (minor: string) => ({ amountMinor: minor, currency: "USD" });
    const short: FundingOption = { ...wallet, available: usd("1000"), enabled: false, disabledReason: "Your balance does not cover this order" };
    const split: FundingOption = {
      kind: "SPLIT",
      walletId: null,
      available: usd("1000"),
      walletAmount: usd("1000"),
      cardAmount: usd("1500"),
      enabled: true,
      disabledReason: null,
    };
    const plan = { id: "plan_1", status: "EXECUTING", walletAmount: usd("1000"), cardAmount: usd("1500"), failureCode: null };
    const approved = { ...order, status: "APPROVED" as const };
    const payingBySplit = () =>
      checkoutReducer(checkoutReducer({ kind: "loading" }, { type: "loaded", order, options: [short, cardOn, split] }), { type: "submit" });

    it("prefers balance + card over card alone when the balance is short", () => {
      expect(payingBySplit()).toMatchObject({ kind: "paying", selected: "SPLIT" });
    });

    it("keeps the plan through to the receipt", () => {
      const processing = checkoutReducer(payingBySplit(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING"), plan });
      expect(processing).toMatchObject({ kind: "processing", via: "SPLIT", plan });
      const paid = checkoutReducer(processing, { type: "attemptUpdated", attempt: attempt("CAPTURED") });
      expect(paid).toMatchObject({ kind: "paid", plan });
    });

    it("goes back to balance + card when the card leg is declined", () => {
      const processing = checkoutReducer(payingBySplit(), { type: "attemptStarted", order: approved, attempt: attempt("PENDING"), plan });
      const state = checkoutReducer(processing, { type: "attemptUpdated", attempt: attempt("DECLINED") });
      expect(state).toMatchObject({ kind: "ready", selected: "SPLIT", order: { status: "CREATED" }, error: { code: "DECLINED" } });
    });
  });
});

describe("offered", () => {
  it("lists ways that work before ways that do not, and leaves out a split that is not on offer", () => {
    const empty: FundingOption = { ...wallet, enabled: false, disabledReason: "Your balance does not cover this order" };
    const split: FundingOption = { ...card, kind: "SPLIT" };
    expect(offered([empty, split, cardOn]).map((option) => option.kind)).toEqual(["CARD", "WALLET"]);
  });
});
