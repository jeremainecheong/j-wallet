// The checkout page as a state machine, kept free of React so it can be
// tested on its own.
import type { FundingKind, FundingOption, FundingPlan, Order, Payment, PaymentAttempt, UserError } from "@/graphql/checkout";
import type { Money } from "@/lib/money";
import { afterReward, atMost, CARD_MINIMUM as CARD_MINIMUM_MINOR } from "@/lib/rewards";

export type CheckoutState =
  | { kind: "loading" }
  // Someone paying by card without an account chose to sign in instead.
  | { kind: "signIn"; order: Order }
  | { kind: "notFound" }
  | { kind: "loadFailed"; message: string }
  | { kind: "ready"; order: Order; options: FundingOption[]; selected: FundingKind | null; error: UserError | null }
  | { kind: "paying"; order: Order; options: FundingOption[]; selected: FundingKind }
  // A card attempt is with Stripe: poll it until it settles.
  // via is how the buyer chose to pay (CARD or SPLIT); plan is SPLIT's legs.
  | {
      kind: "processing";
      order: Order;
      options: FundingOption[];
      attempt: PaymentAttempt;
      slow: boolean;
      via?: FundingKind;
      plan?: FundingPlan | null;
    }
  | { kind: "paid"; order: Order; payment: Payment | null; attempt: PaymentAttempt | null; plan?: FundingPlan | null };

export type CheckoutEvent =
  | { type: "loaded"; order: Order; options: FundingOption[]; attempt?: PaymentAttempt | null }
  | { type: "signIn" }
  // The amount changed (typed on a payment link, a tip), or how much of it was paid ahead.
  | { type: "repriced"; amount: Money; prepaid?: Money | null; reward?: Money | null }
  | { type: "notFound" }
  | { type: "loadFailed"; message: string }
  | { type: "reload" }
  | { type: "select"; kind: FundingKind }
  | { type: "submit" }
  | { type: "approved"; order: Order; payment: Payment }
  | { type: "attemptStarted"; order: Order; attempt: PaymentAttempt; plan?: FundingPlan | null }
  | { type: "attemptUpdated"; attempt: PaymentAttempt }
  | { type: "slow" }
  // The order was read again behind a refusal, which stays on screen.
  | { type: "refreshed"; order: Order; options: FundingOption[] }
  // The buyer put a code on the order, or took it off.
  | { type: "discounted"; order: Order; options: FundingOption[] }
  // The order now exists, or could not be made, for someone who pays in another window.
  | { type: "opened"; order?: Order; error?: UserError }
  | { type: "rejected"; error: UserError; order?: Order | null };

// The buyer's part is done once the card is captured, or authorized for an
// order the merchant captures later.
const SUCCEEDED = new Set(["CAPTURED", "AUTHORIZED", "CAPTURE_REQUESTED"]);
// The attempt ended without taking money; core reopened the order.
const ENDED = new Set(["DECLINED", "FAILED", "CANCELED"]);

export function attemptSucceeded(attempt: PaymentAttempt): boolean {
  return SUCCEEDED.has(attempt.status);
}

export function attemptEnded(attempt: PaymentAttempt): boolean {
  return SUCCEEDED.has(attempt.status) || ENDED.has(attempt.status);
}

// Wallet first (no card needed), then balance + card, then card alone.
const PREFERENCE: FundingKind[] = ["WALLET", "SPLIT", "CARD"];

// What the buyer is shown: ways that work first, ways that do not (an empty balance) after them.
export function offered(options: FundingOption[]): FundingOption[] {
  const shown = options.filter((option) => option.kind !== "SPLIT" || option.enabled);
  return [...shown.filter((option) => option.enabled), ...shown.filter((option) => !option.enabled)];
}

export function firstEnabled(options: FundingOption[]): FundingKind | null {
  for (const kind of PREFERENCE) if (options.some((option) => option.kind === kind && option.enabled)) return kind;
  return options.find((option) => option.enabled)?.kind ?? null;
}

export const CARD_ONLY: FundingOption[] = [{ kind: "CARD", walletId: null, available: null, enabled: true, disabledReason: null }];

// A link's price is never lower.
const CARD_MINIMUM = BigInt(CARD_MINIMUM_MINOR);

// The ways to pay an amount that has no order yet, from the buyer's balance (null: not signed in). The same rules as
// Checkout.funding_options in edge_api, which decides once the order exists. reward is what the shop takes off the price
// when all of it comes from the balance.
export function draftOptions(available: Money | null, amount: Money, reward: Money | null = null): FundingOption[] {
  if (!available) return CARD_ONLY;
  const balance = BigInt(available.amountMinor);
  const price = BigInt(amount.amountMinor);
  const enough = balance >= price - BigInt(reward?.amountMinor ?? 0);
  const wallet: FundingOption = {
    kind: "WALLET",
    walletId: null,
    available,
    enabled: enough,
    disabledReason: enough ? null : "Your balance does not cover this",
  };
  // The card part has to be enough to charge at all, so the balance may pay a little less than it holds.
  const most = price - CARD_MINIMUM;
  const fromWallet = balance < most ? balance : most;
  if (enough || fromWallet <= BigInt(0)) return [wallet, ...CARD_ONLY];
  const walletAmount = { ...amount, amountMinor: String(fromWallet) };
  const cardAmount = { ...amount, amountMinor: String(price - fromWallet) };
  return [
    wallet,
    ...CARD_ONLY,
    { kind: "SPLIT", walletId: null, available, walletAmount, cardAmount, enabled: true, disabledReason: null },
  ];
}

// What prepaid money takes off an amount: all of it, or what still leaves enough to charge a card. The same sum as
// Prepaid::Plan in core, which decides.
export function prepaidPart(amount: Money, credit: Money | null): Money | null {
  if (!credit || BigInt(credit.amountMinor) <= BigInt(0) || amount.amountMinor === "0") return null;
  const price = BigInt(amount.amountMinor);
  const worth = BigInt(credit.amountMinor);
  const most = price - CARD_MINIMUM;
  const part = worth >= price ? price : worth < most ? worth : most;
  return part > BigInt(0) ? { ...amount, amountMinor: String(part) } : null;
}

export const afterPrepaid = (amount: Money, part: Money | null): Money => (part ? afterReward(amount, part) : amount);

// The ways to pay an order read from the API, when the buyer uses or keeps what they paid ahead. order.prepaid is only
// what an earlier try put on it.
export function waysToPay(found: { order: Order; options: FundingOption[]; credit: Money | null; offer: { usable: Money } | null }, use: boolean): FundingOption[] {
  const { order, options, credit, offer } = found;
  if (!payable(order) || !(credit || order.prepaid)) return options;
  const left = afterPrepaid(order.amount, use ? prepaidPart(order.amount, credit) : null);
  return draftOptions(options.find((option) => option.kind === "WALLET")?.available ?? null, left, offer && atMost(offer.usable, left));
}

export function payable(order: Order): boolean {
  return order.status === "CREATED";
}

export function declineMessage(attempt: PaymentAttempt): string {
  if (attempt.status === "CANCELED") return "The card payment was canceled. Nothing was charged.";
  const reason = attempt.failureMessage ? ` ${attempt.failureMessage.replace(/\.?$/, ".")}` : "";
  return `Your card was not charged.${reason} Try another card or your wallet.`;
}

function settle(
  order: Order,
  options: FundingOption[],
  attempt: PaymentAttempt,
  via: FundingKind = "CARD",
  plan: FundingPlan | null = null,
): CheckoutState | null {
  if (attemptSucceeded(attempt)) {
    return { kind: "paid", order: { ...order, status: "COMPLETED" }, payment: null, attempt, ...(plan ? { plan } : {}) };
  }
  if (ENDED.has(attempt.status)) {
    // A declined SPLIT card leg releases the wallet hold, so the same options stand.
    const reopened = { ...order, status: "CREATED" as const };
    const error = { code: attempt.status, message: declineMessage(attempt) };
    return { kind: "ready", order: reopened, options, selected: via, error };
  }
  return null;
}

export function checkoutReducer(state: CheckoutState, event: CheckoutEvent): CheckoutState {
  switch (event.type) {
    case "loaded": {
      const { order, options, attempt } = event;
      if (order.status === "COMPLETED") return { kind: "paid", order, payment: null, attempt: attempt ?? null };
      if (order.status === "APPROVED" && attempt && !attemptEnded(attempt)) {
        return { kind: "processing", order, options, attempt, slow: false };
      }
      return { kind: "ready", order, options, selected: firstEnabled(options), error: null };
    }
    case "signIn":
      return state.kind === "ready" && payable(state.order) ? { kind: "signIn", order: state.order } : state;
    case "repriced": {
      if (state.kind !== "ready") return state;
      const options = draftOptions(state.options.find((option) => option.kind === "WALLET")?.available ?? null, afterPrepaid(event.amount, event.prepaid ?? null), event.reward);
      const keep = options.some((option) => option.kind === state.selected && option.enabled);
      const selected = keep ? state.selected : firstEnabled(options);
      return { ...state, order: { ...state.order, amount: event.amount }, options, selected, error: null };
    }
    case "notFound":
      return { kind: "notFound" };
    case "loadFailed":
      return { kind: "loadFailed", message: event.message };
    case "reload":
      return { kind: "loading" };
    case "select":
      if (state.kind !== "ready") return state;
      if (!state.options.some((option) => option.kind === event.kind && option.enabled)) return state;
      return { ...state, selected: event.kind, error: null };
    case "submit":
      if (state.kind !== "ready" || !state.selected || !payable(state.order)) return state;
      return { kind: "paying", order: state.order, options: state.options, selected: state.selected };
    case "approved":
      return { kind: "paid", order: event.order, payment: event.payment, attempt: null };
    case "attemptStarted": {
      if (state.kind !== "paying") return state;
      const plan = event.plan ?? null;
      return (
        settle(event.order, state.options, event.attempt, state.selected, plan) ?? {
          kind: "processing",
          order: event.order,
          options: state.options,
          attempt: event.attempt,
          slow: false,
          via: state.selected,
          plan,
        }
      );
    }
    case "attemptUpdated":
      if (state.kind !== "processing" || event.attempt.id !== state.attempt.id) return state;
      return settle(state.order, state.options, event.attempt, state.via, state.plan) ?? { ...state, attempt: event.attempt };
    case "slow":
      return state.kind === "processing" ? { ...state, slow: true } : state;
    case "discounted":
    case "refreshed": {
      if (state.kind !== "ready") return state;
      const { order, options } = event;
      if (order.status === "COMPLETED") return { kind: "paid", order, payment: null, attempt: null };
      const stands = options.some((option) => option.kind === state.selected && option.enabled);
      const error = event.type === "refreshed" ? state.error : null;
      return { ...state, order, options, selected: stands ? state.selected : firstEnabled(options), error };
    }
    case "opened":
      return state.kind === "ready" ? { ...state, order: event.order ?? state.order, error: event.error ?? null } : state;
    case "rejected":
      if (state.kind !== "paying") return state;
      if (event.order?.status === "COMPLETED") return { kind: "paid", order: event.order, payment: null, attempt: null };
      return { kind: "ready", order: event.order ?? state.order, options: state.options, selected: state.selected, error: event.error };
  }
}
