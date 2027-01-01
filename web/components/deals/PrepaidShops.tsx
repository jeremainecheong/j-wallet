"use client";

import { useState } from "react";
import { Section, TextButton } from "@/app/(buyer)/wallet/parts";
import { ShopMark } from "@/components/brand/ShopMark";
import type { BuyerShop } from "@/graphql/deals";
import { formatMoney } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { DealButtons } from "./DealButtons";

const SHOWN = 2;

// Money that one shop takes, and what the buyer's shops sell ahead. Nothing at all until there is some.
export function PrepaidShops({ shops }: { shops: BuyerShop[] | null }) {
  const [all, setAll] = useState(false);
  if (!shops || shops.length === 0) return null;
  const shown = all ? shops : shops.slice(0, SHOWN);
  return (
    <Section
      title="Prepaid"
      action={shops.length > SHOWN ? <TextButton onClick={() => setAll(!all)}>{all ? "Show less" : `See all ${shops.length}`}</TextButton> : null}
    >
      <ul className="space-y-3" data-testid="prepaid-shops">
        {shown.map((shop) => (
          <Shop key={`${shop.merchantId}${shop.held.currency}`} shop={shop} />
        ))}
      </ul>
    </Section>
  );
}

function Shop({ shop: { merchantName, held, frozen, deals } }: { shop: BuyerShop }) {
  const name = merchantName ?? "A shop";
  const has = !isZero(held);
  return (
    <li className="surface space-y-4 p-4">
      <div className="flex items-center gap-3">
        <ShopMark name={merchantName} />
        <div className="min-w-0 flex-1">
          <p className="truncate text-sm font-medium">{name}</p>
          <p className="text-muted-foreground text-sm text-pretty">{!isZero(frozen) ? `${formatMoney(frozen)} is being checked` : has ? "Used first when you pay here" : "Pay ahead and get a little more"}</p>
        </div>
        {has && (
          <p className="shrink-0 text-right">
            <span className="tabular block text-lg leading-tight font-semibold">{formatMoney(held)}</span>
            <span className="text-muted-foreground text-xs">to spend here</span>
          </p>
        )}
      </div>
      {deals.length > 0 && <DealButtons name={name} deals={deals} />}
    </li>
  );
}
