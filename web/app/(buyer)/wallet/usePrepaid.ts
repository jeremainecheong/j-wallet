"use client";

import { useEffect, useState } from "react";
import { PREPAID_QUERY, type BuyerShop, type PrepaidData } from "@/graphql/deals";
import { graphql } from "@/lib/graphql";

// What the buyer paid for ahead and where. An extra on the home view, so a failed read leaves the last answer, or nothing.
export function usePrepaid(version: number): BuyerShop[] | null {
  const [shops, setShops] = useState<BuyerShop[] | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    graphql<PrepaidData>(PREPAID_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setShops(viewer?.prepaid ?? []))
      .catch(() => {});
    return () => controller.abort();
  }, [version]);
  return shops;
}
