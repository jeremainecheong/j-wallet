import "server-only";
import { cache } from "react";
import { PAYMENT_LINK_QUERY, type PaymentLink, type PaymentLinkData } from "@/graphql/paymentLinks";
import { publicRead } from "./api";

// What a payment link sells, read once per page.
export const paymentLink = cache(
  async (code: string): Promise<PaymentLink | null> => (await publicRead<PaymentLinkData>(PAYMENT_LINK_QUERY, { code })).paymentLink,
);
