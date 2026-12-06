// The checkout page as a state machine, kept free of React so it can be
// tested on its own.
import type { FundingKind, FundingOption, Order, Payment, UserError } from "@/graphql/checkout";

export type CheckoutState =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "notFound" }
  | { kind: "loadFailed"; message: string }
  | { kind: "ready"; order: Order; options: FundingOption[]; selected: FundingKind | null; error: UserError | null }
  | { kind: "paying"; order: Order; options: FundingOption[]; selected: FundingKind }
  | { kind: "paid"; order: Order; payment: Payment | null };

export type CheckoutEvent =
  | { type: "loaded"; order: Order; options: FundingOption[] }
  | { type: "signedOut" }
  | { type: "notFound" }
  | { type: "loadFailed"; message: string }
  | { type: "reload" }
  | { type: "select"; kind: FundingKind }
  | { type: "submit" }
  | { type: "approved"; order: Order; payment: Payment }
  | { type: "rejected"; error: UserError; order?: Order | null };

export function firstEnabled(options: FundingOption[]): FundingKind | null {
  return options.find((option) => option.enabled)?.kind ?? null;
}

export function payable(order: Order): boolean {
  return order.status === "CREATED" && order.intent === "CAPTURE";
}

export function checkoutReducer(state: CheckoutState, event: CheckoutEvent): CheckoutState {
  switch (event.type) {
    case "loaded":
      if (event.order.status === "COMPLETED") return { kind: "paid", order: event.order, payment: null };
      return { kind: "ready", order: event.order, options: event.options, selected: firstEnabled(event.options), error: null };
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
      return { kind: "paid", order: event.order, payment: event.payment };
    case "rejected":
      if (state.kind !== "paying") return state;
      if (event.order?.status === "COMPLETED") return { kind: "paid", order: event.order, payment: null };
      return { kind: "ready", order: event.order ?? state.order, options: state.options, selected: state.selected, error: event.error };
  }
}
