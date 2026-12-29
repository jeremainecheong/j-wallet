// Buying from a payment link, against edge_api's schema.
import type { Money } from "@/lib/money";
import { ORDER_REWARD_FIELDS, type OrderReward } from "./rewards";
import { ORDER_FIELDS, type Order, type UserError } from "./checkout";

const MONEY = `{ amountMinor currency }`;

export type PaymentLink = {
  code: string;
  title: string;
  description: string | null;
  merchantName: string;
  pricing: "FIXED" | "OPEN";
  // FIXED only.
  amount: Money | null;
  // OPEN only.
  minimum: Money | null;
  maximum: Money | null;
  suggested: Money | null;
  remaining: number | null;
  availability: "OPEN" | "SOLD_OUT" | "CLOSED" | "PAUSED";
};

export const PAYMENT_LINK_QUERY = `
  query PaymentLink($code: String!) {
    paymentLink(code: $code) {
      code title description merchantName pricing remaining availability
      amount ${MONEY} minimum ${MONEY} maximum ${MONEY} suggested ${MONEY}
    }
  }
`;

export type PaymentLinkData = { paymentLink: PaymentLink | null };

// What the signed-in buyer could pay with, before there is an order.
export const LINK_BUYER_QUERY = `
  query LinkBuyer($currency: String!, $code: String!) {
    viewer { id wallet(currency: $currency) { available ${MONEY} } }
    paymentLinkReward(code: $code) { ${ORDER_REWARD_FIELDS} }
    paymentLinkPrepaid(code: $code) ${MONEY}
  }
`;

// The shop's offer to someone who has not signed in.
export const LINK_REWARD_QUERY = `
  query LinkReward($code: String!) { paymentLinkReward(code: $code) { ${ORDER_REWARD_FIELDS} } }
`;

export type LinkRewardData = { paymentLinkReward: OrderReward | null };

export type LinkBuyerData = LinkRewardData & { viewer: { id: string; wallet: { available: Money } } | null; paymentLinkPrepaid: Money | null };

export const OPEN_PAYMENT_LINK_ORDER_MUTATION = `
  mutation OpenPaymentLinkOrder($input: OpenPaymentLinkOrderInput!) {
    openPaymentLinkOrder(input: $input) {
      order { ${ORDER_FIELDS} }
      errors { code message }
    }
  }
`;

export type OpenPaymentLinkOrderData = { openPaymentLinkOrder: { order: Order | null; errors: UserError[] } };
export type OpenPaymentLinkOrderVariables = { input: { code: string; amountMinor: string; idempotencyKey: string } };
