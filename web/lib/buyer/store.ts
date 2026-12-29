import "server-only";
import { cache } from "react";
import { STORE_ORDER_QUERY, STORE_QUERY, type StoreData, type StoreFront, type StoreOrder, type StoreOrderData } from "@/graphql/store";
import { publicRead } from "./api";

export const storeFront = cache(async (slug: string): Promise<StoreFront | null> => (await publicRead<StoreData>(STORE_QUERY, { slug })).store);
export const storeOrder = cache(async (code: string): Promise<StoreOrder | null> => (await publicRead<StoreOrderData>(STORE_ORDER_QUERY, { code })).storeOrder);
