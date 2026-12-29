"use client";

import { useEffect, useState } from "react";
import { SUBSCRIPTIONS_QUERY, type Subscription, type SubscriptionsData } from "@/graphql/subscriptions";
import { graphql } from "@/lib/graphql";

// What the buyer is subscribed to now. An extra on the home view, so a failed read leaves the last answer, or nothing.
export function useSubscriptions(version: number): Subscription[] | null {
  const [subscriptions, setSubscriptions] = useState<Subscription[] | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    graphql<SubscriptionsData>(SUBSCRIPTIONS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setSubscriptions((viewer?.subscriptions ?? []).filter(({ status }) => status !== "CANCELED")))
      .catch(() => {});
    return () => controller.abort();
  }, [version]);
  return subscriptions;
}
