import "server-only";
import { cache } from "react";
import { SUBSCRIPTION_OFFER_QUERY, type Offer, type SubscriptionOfferData } from "@/graphql/subscriptions";
import { publicRead } from "./api";

// What a plan's page offers to anyone, read once per page.
export const subscriptionOffer = cache(
  async (code: string): Promise<Offer | null> =>
    (await publicRead<SubscriptionOfferData>(SUBSCRIPTION_OFFER_QUERY, { code, currency: "USD" })).subscriptionOffer,
);
