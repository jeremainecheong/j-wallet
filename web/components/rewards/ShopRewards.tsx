"use client";

import { useState } from "react";
import { TextButton } from "@/app/(buyer)/wallet/parts";
import { StruckCoin } from "@/components/coin/StruckCoin";
import type { ShopReward } from "@/graphql/rewards";
import { formatMoney } from "@/lib/money";
import { endsText, isZero, offerText, readyFirst, stampsNeeded, toSpend } from "@/lib/rewards";
import { cn } from "@/lib/utils";

// The top of the wallet: a loyalty card for every shop that gives something back, the ones with something to spend first.
// A row to swipe, or all of them at once.
export function ShopRewards({ rewards }: { rewards: ShopReward[] }) {
  const [all, setAll] = useState(false);
  const cards = readyFirst(rewards);
  const spend = toSpend(rewards);
  return (
    <section aria-labelledby="your-shops" className="space-y-6">
      <div className="flex min-h-8 items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="your-shops" className="font-display text-[1.7rem] leading-tight md:text-[2.1rem]">
            Your shops
          </h2>
          <p className="text-muted-foreground mt-1 text-pretty" data-testid="to-spend">
            {spend ? `${formatMoney(spend.total)} to spend at ${spend.shops === 1 ? "one of them" : `${spend.shops} of them`}` : "Every visit counts, whichever way you pay."}
          </p>
        </div>
        {cards.length > 1 && (
          <span className={cn("-mr-3.5", cards.length <= 4 && "lg:hidden")}>
            <TextButton onClick={() => setAll(!all)}>{all ? "Show less" : `See all ${cards.length}`}</TextButton>
          </span>
        )}
      </div>
      <ul
        data-testid="shop-rewards"
        // A row that scrolls has to be reachable by keyboard.
        tabIndex={all ? undefined : 0}
        aria-labelledby="your-shops"
        className={cn(
          "focus-visible:ring-ring/50 rounded-2xl outline-none focus-visible:ring-[3px]",
          all
            ? "grid gap-x-6 gap-y-10 sm:grid-cols-2 lg:grid-cols-4"
            : "-mx-4 flex snap-x snap-mandatory scroll-px-4 gap-7 overflow-x-auto px-4 pb-1 [scrollbar-width:none] lg:mx-0 lg:scroll-px-0 lg:px-0",
        )}
      >
        {cards.map((reward) => (
          <ShopCard
            key={`${reward.merchantId}${reward.credit.currency}`}
            reward={reward}
            className={all ? undefined : cards.length === 1 ? "w-full max-w-md" : "w-52 shrink-0 snap-start lg:w-[calc((100%-5.25rem)/4)]"}
          />
        ))}
      </ul>
    </section>
  );
}

function ShopCard({ reward, className }: { reward: ShopReward; className?: string }) {
  const { program, credit, stamps, merchantName: name } = reward;
  const ready = !isZero(credit);
  const card = program?.kind === "STAMPS";
  const ends = ready || stamps > 0 ? endsText(reward.expiresAt, new Date()) : null;
  const left = program && card ? stampsNeeded(program) - stamps : 0;
  return (
    <li className={cn("flex flex-col", className)}>
      <StruckCoin name={name ?? "?"} size={320} className="size-32" />
      <p className="mt-5 truncate text-[1.05rem] font-semibold tracking-tight">{name ?? "A shop"}</p>
      <p className="text-muted-foreground mt-0.5 text-sm text-pretty">{program ? offerText(program) : "No longer gives rewards. Yours still counts."}</p>
      <div className="mt-auto pt-5">
        {(ready || !card) && (
          <p className="flex items-baseline gap-2">
            <span className="tabular text-2xl leading-none font-semibold tracking-tight">{formatMoney(credit)}</span>
            <span className="text-muted-foreground text-sm">{ready ? "to spend here" : "so far"}</span>
          </p>
        )}
        {card && !(ready && stamps === 0) && <StampLine of={stampsNeeded(program)} have={stamps} className={ready ? "mt-4" : undefined} />}
        {(card || ends) && !(ready && !ends) && (
          <p className="text-muted-foreground mt-3 text-sm text-pretty">
            {!ready && (left === 1 ? "One more visit fills the card." : `${left} more visits fill the card.`)}
            {ends && ` ${ends}.`}
          </p>
        )}
      </div>
    </li>
  );
}

// How full the card is, as one line in as many parts as it has places.
function StampLine({ of, have, className }: { of: number; have: number; className?: string }) {
  return (
    <div role="img" aria-label={`${have} of ${of} stamps`} className={cn("flex gap-1", className)}>
      {Array.from({ length: of }, (_, i) => (
        <span key={i} className={cn("h-1 flex-1 rounded-full", i < have ? "bg-foreground" : "bg-foreground/12")} />
      ))}
    </div>
  );
}
