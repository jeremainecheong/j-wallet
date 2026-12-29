// Gift cards, against edge_api's schema.
import type { Money } from "@/lib/money";
import { ORDER_FIELDS, TAX_FIELDS, type Order, type UserError } from "./checkout";

const MONEY = `{ amountMinor currency }`;

// The shop behind a page that sells gift cards. Null while it sells none.
export type GiftShop = { merchantName: string; least: Money; most: Money };
export type GiftShopData = { giftShop: GiftShop | null };
export const GIFT_SHOP_QUERY = `
  query GiftShop($code: String!) { giftShop(code: $code) { merchantName least ${MONEY} most ${MONEY} } }
`;

export type GiftCard = {
  code: string;
  merchantName: string;
  // What it was bought for.
  value: Money;
  // Null when it is in somebody else's wallet.
  left: Money | null;
  state: "READY" | "CHECKING" | "EMPTY" | "CANCELLED" | "SAVED";
  yours: boolean;
  fromName: string;
  toName: string;
  message: string;
};
const GIFT_CARD_FIELDS = `code merchantName value ${MONEY} left ${MONEY} state yours fromName toName message`;

export type GiftCardData = { giftCard: GiftCard | null };
export const GIFT_CARD_QUERY = `
  query GiftCard($code: String!) { giftCard(code: $code) { ${GIFT_CARD_FIELDS} } }
`;

export type BoughtGiftCard = {
  // Null until it is paid for.
  code: string | null;
  merchantName: string;
  value: Money;
  toName: string;
  // Null when whoever bought it passes it on.
  toEmail: string | null;
};
export type BoughtGiftCardData = { boughtGiftCard: BoughtGiftCard | null };
export const BOUGHT_GIFT_CARD_QUERY = `
  query BoughtGiftCard($orderId: ID!, $token: String) {
    boughtGiftCard(orderId: $orderId, token: $token) { code merchantName value ${MONEY} toName toEmail }
  }
`;

export type BuyGiftCardInput = {
  shopCode: string;
  amountMinor: string;
  fromName: string;
  toName: string;
  message: string;
  toEmail: string;
  idempotencyKey: string;
};
export type BuyGiftCardData = { buyGiftCard: { order: { id: string } | null; token: string | null; errors: UserError[] } };
export const BUY_GIFT_CARD_MUTATION = `
  mutation BuyGiftCard($input: BuyGiftCardInput!) {
    buyGiftCard(input: $input) { order { id } token errors { code message } }
  }
`;

export type ClaimGiftCardData = { claimGiftCard: { giftCard: GiftCard | null; errors: UserError[] } };
export const CLAIM_GIFT_CARD_MUTATION = `
  mutation ClaimGiftCard($input: ClaimGiftCardInput!) {
    claimGiftCard(input: $input) { giftCard { ${GIFT_CARD_FIELDS} } errors { code message } }
  }
`;

export type RemoveGiftCardsData = { removeGiftCards: { order: Order | null; errors: UserError[] } };
export const REMOVE_GIFT_CARDS_MUTATION = `
  mutation RemoveGiftCards($input: RemoveGiftCardsInput!) {
    removeGiftCards(input: $input) { order { ${ORDER_FIELDS} ${TAX_FIELDS} } errors { code message } }
  }
`;
