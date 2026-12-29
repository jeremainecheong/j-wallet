import "server-only";
import { cache } from "react";
import { GIFT_CARD_QUERY, GIFT_SHOP_QUERY, type GiftCard, type GiftCardData, type GiftShop, type GiftShopData } from "@/graphql/giftCards";
import { publicRead } from "./api";

// The shop behind a page that sells gift cards, and a card by its code, each read once per page.
export const giftShop = cache(async (code: string): Promise<GiftShop | null> => (await publicRead<GiftShopData>(GIFT_SHOP_QUERY, { code })).giftShop);
export const giftCard = cache(async (code: string): Promise<GiftCard | null> => (await publicRead<GiftCardData>(GIFT_CARD_QUERY, { code })).giftCard);
