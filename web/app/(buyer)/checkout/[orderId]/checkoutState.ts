// The checkout page as a state machine, kept free of React so it can be
// tested on its own.
import type { FundingKind, FundingOption, FundingPlan, Order, Payment, PaymentAttempt, UserError } from "@/graphql/checkout";

export type CheckoutState =
  | { kind: "loading" }
  | { kind: "signedOut" }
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
  | { type: "signedOut" }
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

export function payable(order: Order): boolean {
  return order.status === "CREATED";
}

function declineMessage(attempt: PaymentAttempt): string {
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
    case "signedOut":
      return { kind: "signedOut" };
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
    case "refreshed": {
      if (state.kind !== "ready") return state;
      const { order, options } = event;
      if (order.status === "COMPLETED") return { kind: "paid", order, payment: null, attempt: null };
      const stands = options.some((option) => option.kind === state.selected && option.enabled);
      return { ...state, order, options, selected: stands ? state.selected : firstEnabled(options) };
    }
    case "rejected":
      if (state.kind !== "paying") return state;
      if (event.order?.status === "COMPLETED") return { kind: "paid", order: event.order, payment: null, attempt: null };
      return { kind: "ready", order: event.order ?? state.order, options: state.options, selected: state.selected, error: event.error };
  }
}
