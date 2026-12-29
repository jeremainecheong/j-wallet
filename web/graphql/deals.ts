// Prepaid deals: money to spend at one shop, sold for less than it is worth there. Against edge_api's schema.
import type { Money } from "@/lib/money";
import { ORDER_FIELDS, type Order, type UserError } from "./checkout";

const MONEY = `{ amountMinor currency }`;
const DEAL_FIELDS = `id item { name pieces paidPieces } price ${MONEY} value ${MONEY}`;

// price is what the buyer pays, value what they can then spend at the shop.
// item: the same deal put in things, 10 flat whites for the price of 9.
export type Deal = { id: string; item: { name: string; pieces: number; paidPieces: number } | null; price: Money; value: Money };
export type ShopDeals = { merchantId: string; merchantName: string | null; deals: Deal[] };
// held is paid for and not spent yet, frozen the part of it that waits while the payment for it is checked; deals is empty when the shop sells none.
export type BuyerShop = ShopDeals & { held: Money; frozen: Money };

// Exactly one of these.
export type DealShop = { merchantId: string } | { orderId: string } | { paymentLinkCode: string } | { tillSaleCode: string };

export const SHOP_DEALS_QUERY = `
  query ShopDeals($shop: DealShop!, $currency: String!) {
    shopDeals(shop: $shop, currency: $currency) { merchantId merchantName deals { ${DEAL_FIELDS} } }
  }
`;
export type ShopDealsData = { shopDeals: ShopDeals | null };
export type ShopDealsVariables = { shop: DealShop; currency: string };

export const PREPAID_QUERY = `
  query Prepaid { viewer { id prepaid { merchantId merchantName held ${MONEY} frozen ${MONEY} deals { ${DEAL_FIELDS} } } } }
`;
export type PrepaidData = { viewer: { id: string; prepaid: BuyerShop[] } | null };

// Right after paying: what the buyer has at that shop, and what it sells ahead.
export const PREPAID_HERE_QUERY = PREPAID_QUERY.replace("query Prepaid {", "query PrepaidHere($orderId: ID!) { orderPreview(orderId: $orderId) { merchantId }");
export type PrepaidHereData = PrepaidData & { orderPreview: { merchantId: string } | null };

export const BUY_DEAL_MUTATION = `
  mutation BuyDeal($input: BuyDealInput!) {
    buyDeal(input: $input) { order { ${ORDER_FIELDS} } errors { code message } }
  }
`;
export type BuyDealData = { buyDeal: { order: Order | null; errors: UserError[] } };
export type BuyDealVariables = { input: { dealId: string; idempotencyKey: string } };
