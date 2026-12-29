"use client";

import { useState } from "react";
import { TextButton } from "@/app/(buyer)/wallet/parts";
import { Coin } from "@/components/brand/Coin";
import type { ShopReward } from "@/graphql/rewards";
import { formatMoney } from "@/lib/money";
import { endsText, isZero, offerText, readyFirst, stampsNeeded, toSpend } from "@/lib/rewards";
import { cn } from "@/lib/utils";
import { StampCard } from "./StampCard";

// The top of the wallet: a loyalty card for every shop that gives something back, the ones with something to spend first.
// A row to swipe, or all of them at once.
export function ShopRewards({ rewards }: { rewards: ShopReward[] }) {
  const [all, setAll] = useState(false);
  const cards = readyFirst(rewards);
  const spend = toSpend(rewards);
  return (
    <section aria-labelledby="your-shops" className="space-y-3">
      <div className="flex min-h-8 items-end justify-between gap-3 px-1">
        <div className="min-w-0">
          <h2 id="your-shops" className="font-display text-2xl leading-tight">
            Your shops
          </h2>
          <p className="text-muted-foreground text-sm text-pretty" data-testid="to-spend">
            {spend ? `${formatMoney(spend.total)} to spend at ${spend.shops === 1 ? "one of them" : `${spend.shops} of them`}` : "Every visit counts, whichever way you pay."}
          </p>
        </div>
        {cards.length > 1 && (
          <TextButton onClick={() => setAll(!all)}>{all ? "Show less" : `See all ${cards.length}`}</TextButton>
        )}
      </div>
      <ul
        data-testid="shop-rewards"
        // A row that scrolls has to be reachable by keyboard.
        tabIndex={all ? undefined : 0}
        aria-labelledby="your-shops"
        className={cn(
          "focus-visible:ring-ring/50 rounded-[1.75rem] outline-none focus-visible:ring-[3px]",
          all
            ? "grid gap-3 sm:grid-cols-2 lg:grid-cols-3"
            : "-mx-4 flex snap-x snap-mandatory scroll-px-4 gap-3 overflow-x-auto px-4 pb-1 [scrollbar-width:none] lg:mx-0 lg:scroll-px-0 lg:px-0",
        )}
      >
        {cards.map((reward) => (
          <ShopCard
            key={`${reward.merchantId}${reward.credit.currency}`}
            reward={reward}
            className={all ? undefined : cards.length === 1 ? "w-full max-w-md" : "w-[min(19rem,82vw)] shrink-0 snap-start"}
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
    <li className={cn("bg-brand ring-foil relative isolate flex flex-col gap-4 overflow-hidden rounded-[1.75rem] p-5 text-white", className)}>
      <div className="flex items-center gap-3">
        <Coin name={name} className="ring-2 ring-white/40" />
        <div className="min-w-0 flex-1">
          <p className="truncate font-medium">{name ?? "A shop"}</p>
          <p className="text-sm text-pretty text-white/75">{program ? offerText(program) : "No longer gives rewards. Yours still counts."}</p>
        </div>
      </div>
      {(ready || !card) && (
        <p className="mt-auto">
          <span className="tabular block text-3xl leading-none font-semibold tracking-tight">{formatMoney(credit)}</span>
          <span className="mt-1.5 block text-sm text-white/75">{ready ? "to spend here" : "Nothing to spend yet"}</span>
        </p>
      )}
      {card && program.every && !(ready && stamps === 0) && <StampCard name={name} every={program.every} stamps={stamps} className="mt-auto" />}
      {(card || ready) && (
        <p className="text-sm text-pretty text-white/75">
          {ready ? "It comes off when you pay, by card too." : left === 1 ? "One more visit fills the card." : `${left} more visits fill the card.`}
          {ends && ` ${ends}.`}
        </p>
      )}
    </li>
  );
}
