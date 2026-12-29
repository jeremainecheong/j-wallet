import "server-only";
import { cache } from "react";
import { headers } from "next/headers";
import { PAYMENT_LINK_QUERY, type PaymentLink, type PaymentLinkData } from "@/graphql/paymentLinks";
import { buyerApi } from "./api";

// What a payment link sells, read once per page. Anyone with the address may see it, so no session is sent.
export const paymentLink = cache(async (code: string): Promise<PaymentLink | null> => {
  const answer = await buyerApi(JSON.stringify({ query: PAYMENT_LINK_QUERY, variables: { code } }), {
    session: null,
    forwardedFor: (await headers()).get("x-forwarded-for"),
  });
  const { data, errors } = (await answer.json()) as { data?: PaymentLinkData; errors?: { message: string }[] };
  if (!data || errors?.length) throw new Error(errors?.[0]?.message ?? `The payment link could not be read (${answer.status}).`);
  return data.paymentLink;
});
