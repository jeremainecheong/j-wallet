// Paying a sale at the counter, against edge_api's schema.
import type { Money } from "@/lib/money";
import { ORDER_FIELDS, TAX_FIELDS, type Order, type OrderDiscount, type TaxLine, type UserError } from "./checkout";
import { ORDER_REWARD_FIELDS, type OrderReward } from "./rewards";

const MONEY = `{ amountMinor currency }`;

export type TillSale = {
  code: string;
  merchantName: string;
  status: "WAITING" | "OPENED" | "PAYING" | "PAID" | "CANCELLED" | "EXPIRED";
  lines: { name: string; detail: string | null; quantity: number; price: Money }[];
  // With any tax in it. taxAdded: the tax came on top of the prices of the lines.
  subtotal: Money;
  taxes: TaxLine[];
  taxAdded: boolean;
  taxNumber: string | null;
  // Whether the shop takes tips; tip is set once the customer pressed Pay.
  tips: boolean;
  tip: Money | null;
  // The code on it, already taken off total.
  discount: OrderDiscount | null;
  total: Money;
  // The part of total that a gift card or a deal covered.
  prepaid: Money | null;
  // The number to show at the counter. Null until it is paid.
  confirmation: string | null;
  orderId: string | null;
  expiresAt: string;
  paidAt: string | null;
  paidWith: "BALANCE" | "CARD" | "SPLIT" | "PREPAID" | null;
  // "Harbour, 14 Quay Street". Null when the shop has no locations.
  soldAt: string | null;
  // What the shop's rewards did, once paid. used is part of total.
  reward: { used: Money; earned: Money; stampsEarned: number } | null;
};

// What the signed-in buyer could pay with, before there is an order. The reward's usable part never covers a tip.
export const TILL_BUYER_QUERY = `
  query TillBuyer($currency: String!, $code: String!) {
    viewer { id wallet(currency: $currency) { available ${MONEY} } }
    tillSaleReward(code: $code) { ${ORDER_REWARD_FIELDS} }
    tillSalePrepaid(code: $code) ${MONEY}
  }
`;

export type TillBuyerData = { viewer: { id: string; wallet: { available: Money } } | null; tillSaleReward: OrderReward | null; tillSalePrepaid: Money | null };

export const TILL_REWARD_QUERY = `
  query TillReward($code: String!) {
    tillSaleReward(code: $code) { ${ORDER_REWARD_FIELDS} }
    tillSalePrepaid(code: $code) ${MONEY}
  }
`;

export type TillRewardData = Pick<TillBuyerData, "tillSaleReward" | "tillSalePrepaid">;

export const TILL_SALE_QUERY = `
  query TillSale($code: String!) {
    tillSale(code: $code) {
      code merchantName status tips confirmation orderId expiresAt paidAt paidWith soldAt
      lines { name detail quantity price ${MONEY} }
      taxAdded ${TAX_FIELDS}
      subtotal ${MONEY} tip ${MONEY} total ${MONEY} prepaid ${MONEY}
      discount { code amount ${MONEY} }
      reward { used ${MONEY} earned ${MONEY} stampsEarned }
    }
  }
`;

export type TillSaleData = { tillSale: TillSale | null };

export const OPEN_TILL_ORDER_MUTATION = `
  mutation OpenTillOrder($input: OpenTillOrderInput!) {
    openTillOrder(input: $input) {
      order { ${ORDER_FIELDS} }
      errors { code message }
    }
  }
`;

export type OpenTillOrderData = { openTillOrder: { order: Order | null; errors: UserError[] } };
export type OpenTillOrderVariables = { input: { code: string; tipMinor: string; totalMinor: string } };
