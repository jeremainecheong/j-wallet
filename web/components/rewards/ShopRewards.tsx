"use client";

import { useState } from "react";
import { Coin } from "@/components/brand/Coin";
import type { ShopReward } from "@/graphql/rewards";
import { formatMoney } from "@/lib/money";
import { endsText, isZero, offerText, stampsNeeded } from "@/lib/rewards";
import { StampCard } from "./StampCard";
import { TextButton, Section } from "@/app/(buyer)/wallet/parts";

const SHOWN = 2;

// Where the buyer stands at the shops that give something back. Nothing at all until there is one.
export function ShopRewards({ rewards }: { rewards: ShopReward[] | null }) {
  const [all, setAll] = useState(false);
  if (!rewards || rewards.length === 0) return null;
  const shown = all ? rewards : rewards.slice(0, SHOWN);
  return (
    <Section
      title="Your shops"
      action={rewards.length > SHOWN ? <TextButton onClick={() => setAll(!all)}>{all ? "Show less" : `See all ${rewards.length}`}</TextButton> : null}
    >
      <ul className="space-y-3" data-testid="shop-rewards">
        {shown.map((reward) => (
          <ShopCard key={`${reward.merchantId}${reward.credit.currency}`} reward={reward} />
        ))}
      </ul>
    </Section>
  );
}

function ShopCard({ reward }: { reward: ShopReward }) {
  const { program, credit, stamps, merchantName: name } = reward;
  const ready = !isZero(credit);
  const card = program?.kind === "STAMPS";
  const ends = ready || stamps > 0 ? endsText(reward.expiresAt, new Date()) : null;
  const left = program && card ? stampsNeeded(program) - stamps : 0;
  return (
    <li className="surface space-y-4 p-4">
      <div className="flex items-center gap-3">
        <Coin name={name} />
        <div className="min-w-0 flex-1">
          <p className="truncate text-sm font-medium">{name ?? "A shop"}</p>
          <p className="text-muted-foreground text-sm text-pretty">{program ? offerText(program) : "No longer gives rewards. Yours still counts."}</p>
        </div>
        {ready && (
          <p className="shrink-0 text-right">
            <span className="tabular block text-lg leading-tight font-semibold">{formatMoney(credit)}</span>
            <span className="text-muted-foreground text-xs">to spend here</span>
          </p>
        )}
      </div>
      {card && program.every && <StampCard name={name} every={program.every} stamps={stamps} full={ready && stamps === 0} />}
      {(card || ends) && (
        <p className="text-muted-foreground text-sm">
          {card && (ready ? "Your next visit is on them. It comes off when you pay." : left === 1 ? "One more visit fills the card." : `${left} more visits fill the card.`)}
          {ends && ` ${ends}.`}
        </p>
      )}
    </li>
  );
}
