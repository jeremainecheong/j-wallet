// Buying from a payment link, against edge_api's schema.
import type { Money } from "@/lib/money";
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
  query LinkBuyer($currency: String!) {
    viewer { id wallet(currency: $currency) { available ${MONEY} } }
  }
`;

export type LinkBuyerData = { viewer: { id: string; wallet: { available: Money } } | null };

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
