// Paying a sale at the counter, against edge_api's schema.
import type { Money } from "@/lib/money";
import { ORDER_FIELDS, type Order, type UserError } from "./checkout";

const MONEY = `{ amountMinor currency }`;

export type TillSale = {
  code: string;
  merchantName: string;
  status: "WAITING" | "OPENED" | "PAYING" | "PAID" | "CANCELLED" | "EXPIRED";
  lines: { name: string; quantity: number; price: Money }[];
  subtotal: Money;
  // Whether the shop takes tips; tip is set once the customer pressed Pay.
  tips: boolean;
  tip: Money | null;
  total: Money;
  // The number to show at the counter. Null until it is paid.
  confirmation: string | null;
  orderId: string | null;
  expiresAt: string;
  paidAt: string | null;
  paidWith: "BALANCE" | "CARD" | "SPLIT" | null;
};

// What the signed-in buyer could pay with, before there is an order.
export const TILL_BUYER_QUERY = `
  query TillBuyer($currency: String!) { viewer { id wallet(currency: $currency) { available ${MONEY} } } }
`;

export type TillBuyerData = { viewer: { id: string; wallet: { available: Money } } | null };

export const TILL_SALE_QUERY = `
  query TillSale($code: String!) {
    tillSale(code: $code) {
      code merchantName status tips confirmation orderId expiresAt paidAt paidWith
      lines { name quantity price ${MONEY} }
      subtotal ${MONEY} tip ${MONEY} total ${MONEY}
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
