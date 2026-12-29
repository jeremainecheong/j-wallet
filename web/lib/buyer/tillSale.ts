import "server-only";
import { cache } from "react";
import { TILL_SALE_QUERY, type TillSale, type TillSaleData } from "@/graphql/tillSales";
import { publicRead } from "./api";

// A sale at the counter as its customer sees it. Reading it tells the till that someone has it open.
export const tillSale = cache(async (code: string): Promise<TillSale | null> => (await publicRead<TillSaleData>(TILL_SALE_QUERY, { code })).tillSale);
