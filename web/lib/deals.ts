// What prepaid deals say, and buying one.
import { BUY_DEAL_MUTATION, type BuyDealData, type BuyDealVariables, type Deal } from "@/graphql/deals";
import type { Order, UserError } from "@/graphql/checkout";
import { attemptKey, clearAttemptKey } from "./buyerSession";
import { graphql } from "./graphql";
import { formatMoney, type Money } from "./money";

export const plainMoney = (money: Money) => formatMoney(money).replace(/\.00$/, "");

// "Pay $50, get $55"
export const dealText = ({ price, value }: Deal) => `Pay ${plainMoney(price)}, get ${plainMoney(value)}`;

// "Flat white, 10 for the price of 9"
export const itemText = ({ name, pieces, paidPieces }: NonNullable<Deal["item"]>) => `${name}, ${pieces} for the price of ${paidPieces}`;

// A buyer who took a deal while paying for something goes back to it afterwards. Only to a page of ours that takes payment.
export const comingBack = () => `?then=${encodeURIComponent(window.location.pathname)}`;
export function backTo(search: string): string | null {
  const path = new URLSearchParams(search).get("then");
  return path && /^\/(checkout|pay|t)\/[\w-]+$/.test(path) ? path : null;
}

// Makes the order that sells the deal, to be paid like any other. The same press twice makes one order.
export async function buyDeal(deal: Deal): Promise<{ order: Order } | { error: UserError }> {
  const purchase = `deal:${deal.id}`;
  const { buyDeal: made } = await graphql<BuyDealData, BuyDealVariables>(BUY_DEAL_MUTATION, {
    input: { dealId: deal.id, idempotencyKey: attemptKey(purchase) },
  });
  const [error] = made.errors;
  if (!made.order && error?.code === "RETRY") return { error };
  clearAttemptKey(purchase);
  return made.order ? { order: made.order } : { error: error ?? { code: "INTERNAL", message: "That did not go through." } };
}
