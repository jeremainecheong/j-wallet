// What checkout asks the API, with the differences between an order and a payment link, and between a signed-in buyer and
// a guest, kept out of the page.
import {
  APPLY_CODE_MUTATION,
  APPROVE_ORDER_MUTATION,
  CHECKOUT_QUERY,
  GUEST_PAYMENT_QUERY,
  ORDER_PREVIEW_QUERY,
  PAY_AS_GUEST_MUTATION,
  PAY_WITH_PREPAID_MUTATION,
  PAYMENT_ATTEMPT_QUERY,
  REMOVE_CODE_MUTATION,
  type ApplyCodeData,
  type ApplyCodeVariables,
  type ApproveOrderData,
  type ApproveOrderVariables,
  type CheckoutData,
  type FundingKind,
  type FundingOption,
  type FundingPlan,
  type GuestPaymentData,
  type Order,
  type OrderDiscount,
  type OrderPreviewData,
  type PayAsGuestData,
  type PayAsGuestVariables,
  type PayWithPrepaidData,
  type PayWithPrepaidVariables,
  type Payment,
  type PaymentAttempt,
  type PaymentAttemptData,
  type RemoveCodeData,
  type RemoveCodeVariables,
  type UserError,
} from "@/graphql/checkout";
import { REMOVE_GIFT_CARDS_MUTATION, type RemoveGiftCardsData } from "@/graphql/giftCards";
import {
  LINK_BUYER_QUERY,
  LINK_REWARD_QUERY,
  OPEN_PAYMENT_LINK_ORDER_MUTATION,
  type LinkBuyerData,
  type LinkRewardData,
  type OpenPaymentLinkOrderData,
  type OpenPaymentLinkOrderVariables,
  type PaymentLink,
} from "@/graphql/paymentLinks";
import type { OrderReward, RewardOutcome } from "@/graphql/rewards";
import {
  OPEN_TILL_ORDER_MUTATION,
  TILL_BUYER_QUERY,
  TILL_REWARD_QUERY,
  type OpenTillOrderData,
  type OpenTillOrderVariables,
  type TillBuyerData,
  type TillRewardData,
  type TillSale,
} from "@/graphql/tillSales";
import { attemptKey, clearAttemptKey, markSignedOut, rememberedAttempt, signedInMark } from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import type { Money } from "@/lib/money";
import { atMost } from "@/lib/rewards";
import { linesText } from "@/lib/till/sale";
import { CARD_ONLY, draftOptions } from "./checkoutState";

export type CardChoice = { stripePaymentMethodId: string } | { savedPaymentMethodId: string };

type Found = {
  guest: boolean;
  order: Order;
  options: FundingOption[];
  attempt: PaymentAttempt | null;
  offer: OrderReward | null;
  // What the buyer paid the shop ahead and can spend on it. A guest's is the gift cards they put on it.
  credit: Money | null;
};

// null when nobody is signed in, or the session has ended.
async function asBuyer<T extends { viewer: unknown }>(read: () => Promise<T>): Promise<T | null> {
  if (!signedInMark()) return null;
  try {
    const data = await read();
    return data.viewer ? data : null;
  } catch (error) {
    if (!(error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED")) throw error;
    markSignedOut();
    return null;
  }
}

export async function loadOrder(orderId: string, signal?: AbortSignal): Promise<Found | null> {
  const mine = await asBuyer(() => graphql<CheckoutData, { orderId: string }>(CHECKOUT_QUERY, { orderId }, { signal }));
  const seen = mine ? null : await graphql<OrderPreviewData, { orderId: string }>(ORDER_PREVIEW_QUERY, { orderId }, { signal });
  const order = mine ? mine.checkout?.order : seen?.orderPreview;
  if (!order) return null;
  // A reload while a card payment is in flight picks it back up.
  const remembered = order.status !== "CREATED" ? rememberedAttempt(orderId) : null;
  const attempt = remembered ? await loadAttempt(orderId, remembered.id, signal) : null;
  return { guest: !mine, order, options: mine?.checkout?.fundingOptions ?? CARD_ONLY, attempt, offer: (mine ?? seen)?.orderReward ?? null, credit: (mine ?? seen)?.orderPrepaid ?? null };
}

export const currencyOf = (link: PaymentLink) => (link.amount ?? link.minimum)?.currency ?? "USD";

// Stands in for the order until the buyer presses Pay.
export function draftOrder(link: PaymentLink, chosen: Money | null): Order {
  return {
    id: "",
    merchantReference: link.title,
    merchantName: link.merchantName,
    paymentLinkId: link.code,
    amount: link.amount ?? chosen ?? { amountMinor: "0", currency: currencyOf(link) },
    status: "CREATED",
    intent: "CAPTURE",
  };
}

// chosen is the amount already typed, if the buyer sets it.
export async function loadLink(link: PaymentLink, chosen: Money | null, signal: AbortSignal): Promise<Found> {
  const currency = currencyOf(link);
  const { code } = link;
  const mine = await asBuyer(() => graphql<LinkBuyerData, { currency: string; code: string }>(LINK_BUYER_QUERY, { currency, code }, { signal }));
  const order = draftOrder(link, chosen);
  // Paying must work without it, so a guest's page does not fail over an offer.
  const { paymentLinkReward: offer } =
    mine ?? (await graphql<LinkRewardData, { code: string }>(LINK_REWARD_QUERY, { code }, { signal }).catch(() => ({ paymentLinkReward: null })));
  const options = draftOptions(mine?.viewer?.wallet.available ?? null, order.amount, offer && atMost(offer.usable, order.amount));
  return { guest: !mine, order, options, attempt: null, offer, credit: mine?.paymentLinkPrepaid ?? null };
}

export async function loadAttempt(orderId: string, id: string, signal?: AbortSignal): Promise<PaymentAttempt | null> {
  const token = rememberedAttempt(orderId)?.guestToken;
  if (token) return (await graphql<GuestPaymentData, { token: string }>(GUEST_PAYMENT_QUERY, { token }, { signal })).guestPayment;
  return (await graphql<PaymentAttemptData, { id: string }>(PAYMENT_ATTEMPT_QUERY, { id }, { signal })).paymentAttempt;
}

// The order for a payment link. Asking again after a lost answer finds the same one.
export async function openOrder(link: PaymentLink, amount: Money): Promise<{ order: Order } | { error: UserError }> {
  const purchase = `link:${link.code}:${amount.amountMinor}`;
  const { openPaymentLinkOrder } = await graphql<OpenPaymentLinkOrderData, OpenPaymentLinkOrderVariables>(
    OPEN_PAYMENT_LINK_ORDER_MUTATION,
    { input: { code: link.code, amountMinor: amount.amountMinor, idempotencyKey: attemptKey(purchase) } },
  );
  const { order, errors } = openPaymentLinkOrder;
  if (!order && errors[0]?.code === "RETRY") return { error: errors[0] };
  clearAttemptKey(purchase);
  return order ? { order } : { error: errors[0] ?? { code: "INTERNAL", message: "Payment was not completed." } };
}

// A sale at the counter, as the order it becomes when the customer presses Pay.
export function saleOrder(sale: TillSale, tip: number, discount: OrderDiscount | null, order?: Order): Order {
  return {
    id: sale.orderId ?? "",
    amount: { ...sale.subtotal, amountMinor: String(BigInt(withTip(sale, tip).amountMinor) - BigInt(discount?.amount.amountMinor ?? 0)) },
    discount,
    status: sale.status === "PAYING" ? "APPROVED" : "CREATED",
    intent: "CAPTURE",
    ...order,
    // Named after what was bought, like an order from a payment link.
    merchantReference: linesText(sale),
    merchantName: sale.merchantName,
    paymentLinkId: sale.code,
  };
}

const withTip = ({ subtotal }: TillSale, tip: number): Money => ({ ...subtotal, amountMinor: String(BigInt(subtotal.amountMinor) + BigInt(tip)) });

export async function loadSale(sale: TillSale, tip: number, discount: OrderDiscount | null, signal?: AbortSignal): Promise<Found> {
  const { currency } = sale.subtotal;
  const { code } = sale;
  const remembered = sale.orderId ? rememberedAttempt(sale.orderId) : null;
  const [mine, attempt] = await Promise.all([
    asBuyer(() => graphql<TillBuyerData, { currency: string; code: string }>(TILL_BUYER_QUERY, { currency, code }, { signal })),
    remembered ? loadAttempt(sale.orderId!, remembered.id, signal) : null,
  ]);
  const order = saleOrder(sale, tip, discount);
  const { tillSaleReward: offer, tillSalePrepaid: credit } =
    mine ?? (await graphql<TillRewardData, { code: string }>(TILL_REWARD_QUERY, { code }, { signal }).catch(() => ({ tillSaleReward: null, tillSalePrepaid: null })));
  return { guest: !mine, order, options: draftOptions(mine?.viewer?.wallet.available ?? null, order.amount, offer?.usable), offer, attempt, credit };
}

// Asking again with the same tip finds the same order; another tip replaces it, as long as nothing was paid.
export async function openSaleOrder(sale: TillSale, tip: number): Promise<{ order: Order } | { error: UserError }> {
  const { openTillOrder } = await graphql<OpenTillOrderData, OpenTillOrderVariables>(OPEN_TILL_ORDER_MUTATION, {
    input: { code: sale.code, tipMinor: String(tip), totalMinor: withTip(sale, tip).amountMinor },
  });
  const { order, errors } = openTillOrder;
  return order ? { order: saleOrder(sale, tip, order.discount ?? null, order) } : { error: errors[0] ?? { code: "INTERNAL", message: "Payment was not completed." } };
}

// What somebody does with the codes on an order.
export type CodeChange = { add: string } | { remove: "discount" | "giftCards" };

async function sendCode(orderId: string, change: CodeChange): Promise<{ order: Order | null; errors: UserError[]; giftCard?: boolean }> {
  if ("add" in change) return (await graphql<ApplyCodeData, ApplyCodeVariables>(APPLY_CODE_MUTATION, { input: { orderId, code: change.add } })).applyCode;
  const input = { orderId };
  if (change.remove === "giftCards") return (await graphql<RemoveGiftCardsData, RemoveCodeVariables>(REMOVE_GIFT_CARDS_MUTATION, { input })).removeGiftCards;
  return (await graphql<RemoveCodeData, RemoveCodeVariables>(REMOVE_CODE_MUTATION, { input })).removeCode;
}

// Puts a discount or a gift card on the order, or takes them off. The order comes back with its new price.
export async function changeCode(orderId: string, change: CodeChange): Promise<{ order: Order; giftCard: boolean } | { error: UserError }> {
  const { order, errors, giftCard = false } = await sendCode(orderId, change);
  return order && !errors[0] ? { order, giftCard } : { error: errors[0] ?? { code: "INTERNAL", message: "That did not work. Try again." } };
}

export type Outcome = {
  order: Order | null;
  payment?: Payment | null;
  paymentAttempt: PaymentAttempt | null;
  fundingPlan?: FundingPlan | null;
  guestToken?: string | null;
  reward?: RewardOutcome | null;
  errors: UserError[];
};

// Only the price the page shows is charged: due is what is left after money paid ahead. reward is what the page took off
// that: all of it is used, or nothing is paid.
export async function approve(
  { id: orderId }: Order,
  due: Money,
  usePrepaid: boolean,
  fundingKind: FundingKind,
  card: CardChoice | null,
  walletAmount: Money | null,
  reward: Money | null,
): Promise<Outcome> {
  const { approveOrder } = await graphql<ApproveOrderData, ApproveOrderVariables>(APPROVE_ORDER_MUTATION, {
    input: {
      orderId,
      fundingKind,
      idempotencyKey: attemptKey(orderId),
      expectedMinor: due.amountMinor,
      usePrepaid,
      ...card,
      // Pin the wallet leg shown to the buyer, so a balance change in between
      // cannot silently move more onto the card.
      walletAmountMinor: fundingKind === "SPLIT" ? walletAmount?.amountMinor : undefined,
      rewardMinor: reward?.amountMinor,
    },
  });
  return approveOrder;
}

// due is what is left after gift cards.
export async function payAsGuest({ id: orderId }: Order, due: Money, stripePaymentMethodId: string, email: string): Promise<Outcome> {
  const { payAsGuest: paid } = await graphql<PayAsGuestData, PayAsGuestVariables>(PAY_AS_GUEST_MUTATION, {
    input: { orderId, stripePaymentMethodId, receiptEmail: email.trim() || undefined, expectedMinor: due.amountMinor, idempotencyKey: attemptKey(orderId) },
  });
  return paid;
}

// Nothing is left to pay: what was paid ahead covers the order.
export async function payWithPrepaid({ id: orderId, amount }: Order, email: string): Promise<Outcome> {
  const { payWithPrepaid: paid } = await graphql<PayWithPrepaidData, PayWithPrepaidVariables>(PAY_WITH_PREPAID_MUTATION, {
    input: { orderId, receiptEmail: email.trim() || undefined, expectedMinor: amount.amountMinor, idempotencyKey: attemptKey(orderId) },
  });
  const payment = paid.paymentId ? { id: paid.paymentId, fundingKind: "WALLET" as const, amount: { ...amount, amountMinor: "0" } } : null;
  return { ...paid, payment, paymentAttempt: null };
}
