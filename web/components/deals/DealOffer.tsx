"use client";

import { useEffect, useState } from "react";
import { SHOP_DEALS_QUERY, type Deal, type DealShop, type ShopDeals, type ShopDealsData, type ShopDealsVariables } from "@/graphql/deals";
import { plainMoney } from "@/lib/deals";
import { graphql } from "@/lib/graphql";
import { covers, type Money } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { DealButtons } from "./DealButtons";

// Beside a payment: the cheapest deal that covers it, so a regular pays ahead once instead. Paying must work without it, so
// it shows up when it is known and says nothing when it is not.
export function DealOffer({ shop, name, due, disabled }: { shop: DealShop; name: string; due: Money; disabled: boolean }) {
  const [found, setFound] = useState<ShopDeals | null>(null);
  const [key, id] = Object.entries(shop)[0];
  const { currency } = due;
  useEffect(() => {
    const controller = new AbortController();
    graphql<ShopDealsData, ShopDealsVariables>(SHOP_DEALS_QUERY, { shop: { [key]: id } as DealShop, currency }, { signal: controller.signal })
      .then(({ shopDeals }) => setFound(shopDeals))
      .catch(() => {});
    return () => controller.abort();
  }, [key, id, currency]);
  const deal = !isZero(due) && found?.deals.find((one) => covers(one.value, due));
  if (!deal) return null;
  return (
    <fieldset disabled={disabled} className="rise-in min-w-0 space-y-3 border-t pt-5" data-testid="deal-offer">
      <legend className="sr-only">Pay ahead</legend>
      <h2 className="text-sm font-medium">Come here often?</h2>
      <DealButtons name={name} deals={[deal]} comeBack note={(one) => leaves(one, due)} />
    </fieldset>
  );
}

function leaves({ value }: Deal, due: Money) {
  const left = { ...value, amountMinor: String(BigInt(value.amountMinor) - BigInt(due.amountMinor)) };
  return isZero(left) ? "Covers this payment" : `Covers this and leaves ${plainMoney(left)} for next time`;
}
