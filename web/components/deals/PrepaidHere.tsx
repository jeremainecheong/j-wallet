"use client";

import { useEffect, useState } from "react";
import { PREPAID_HERE_QUERY, type BuyerShop, type PrepaidHereData } from "@/graphql/deals";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { DealButtons } from "./DealButtons";

// Under a receipt: what the buyer has left at this shop, or the deals they could have taken.
export function PrepaidHere({ orderId, name }: { orderId: string; name: string }) {
  const [shop, setShop] = useState<BuyerShop | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    graphql<PrepaidHereData, { orderId: string }>(PREPAID_HERE_QUERY, { orderId }, { signal: controller.signal })
      .then(({ viewer, orderPreview }) => setShop(viewer?.prepaid.find(({ merchantId }) => merchantId === orderPreview?.merchantId) ?? null))
      .catch(() => {}); // the wallet has it too
    return () => controller.abort();
  }, [orderId]);
  const has = shop && !isZero(shop.held);
  if (!shop || (!has && !shop.deals.length)) return null;
  return (
    <section className="surface rise-in mb-6 space-y-3 p-4 text-left" data-testid="prepaid-here">
      {has ? (
        <div className="flex items-center justify-between gap-4 px-1">
          <p className="min-w-0 text-sm">
            <span className="block font-medium">To spend at {name}</span>
            <span className="text-muted-foreground block text-pretty">
              {isZero(shop.frozen) ? "Used first when you pay here" : `${formatMoney(shop.frozen)} is being checked`}
            </span>
          </p>
          <p className="tabular shrink-0 text-2xl font-semibold">{formatMoney(shop.held)}</p>
        </div>
      ) : (
        <>
          <h2 className="px-1 text-sm font-medium">Come here often?</h2>
          <DealButtons name={name} deals={shop.deals} />
        </>
      )}
    </section>
  );
}
