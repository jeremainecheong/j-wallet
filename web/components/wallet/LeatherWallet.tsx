"use client";

import { useId, useState } from "react";
import { preload } from "react-dom";
import { ShopMark } from "@/components/brand/ShopMark";
import { Scan } from "@/components/icons";
import { LitNear } from "@/components/motion/LitNear";
import { Lockup } from "@/components/shell/Logo";
import type { ShopReward } from "@/graphql/rewards";
import { formatMoney } from "@/lib/money";
import { endsText, isZero, offerText, readyFirst, stampsNeeded, toSpend } from "@/lib/rewards";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";
import { Chip } from "./Chip";

// How many shop cards stand in the wallet before "See all".
const STANDING = 4;

const keyOf = ({ merchantId, credit }: ShopReward) => `${merchantId}${credit.currency}`;
const steps = (i: number) => ({ "--i": i }) as React.CSSProperties;

// The wallet as one object: sage green leather, a card for every shop standing in it, the holder's own jwallet card in front,
// and whatever is most useful on the leather itself (children). Tap a card to lift it and read it. A light passes over the
// leather once, and then follows the pointer, or the scroll on a phone.
// Every length follows the wallet's own width, so it is the same object on a phone and on a wide page.
export function LeatherWallet({
  rewards,
  holder,
  onScan,
  children,
  className,
}: {
  // null while they are on their way.
  rewards: ShopReward[] | null;
  holder: string | null;
  onScan?: () => void;
  children: React.ReactNode;
  className?: string;
}) {
  const [all, setAll] = useState(false);
  const [open, setOpen] = useState<string | null>(null);
  // The one with the most to use stands nearest the front.
  const sorted = readyFirst(rewards ?? []);
  const cards = (all ? sorted : sorted.slice(0, STANDING)).reverse();
  const lifted = cards.findIndex((card) => keyOf(card) === open);
  const rows = rewards === null ? 3 : Math.max(cards.length, 1);
  const spend = toSpend(sorted);
  // Both are in the style sheet, where the browser finds them late.
  preload("/art/wallet/leather-front.webp", { as: "image", fetchPriority: "high" });
  preload("/art/wallet/leather-back.webp", { as: "image" });

  return (
    <div className={cn("leather", className)} data-open={lifted >= 0 || undefined} style={{ "--rows": rows } as React.CSSProperties}>
      <div className="flex min-h-11 items-center justify-between gap-3 px-[4.5%] pb-2">
        <h2 id="your-shops" className="sr-only">
          Your shops
        </h2>
        <p className="text-muted-foreground text-[0.95rem] text-pretty" data-testid="to-spend">
          {rewards === null ? " " : spend ? `${formatMoney(spend.total)} to spend at ${spend.shops === 1 ? "one shop" : `${spend.shops} shops`}` : "Every visit counts, whichever way you pay."}
        </p>
        {sorted.length > STANDING && (
          <button
            type="button"
            onClick={() => setAll(!all)}
            className="-mr-2 min-h-11 shrink-0 rounded-xl px-3 text-[0.95rem] font-medium outline-none hover:bg-foreground/5 focus-visible:ring-ring focus-visible:ring-[3px]"
          >
            {all ? "Show less" : `See all ${sorted.length}`}
          </button>
        )}
      </div>

      <div className="relative">
        <span aria-hidden className="leather-back" />
        <ul data-testid="shop-rewards" aria-labelledby="your-shops" aria-busy={rewards === null} className="leather-cards">
          {rewards === null && [0, 1, 2].map((i) => <li key={i} className="leather-card bg-accent" style={steps(i)} />)}
          {rewards?.length === 0 && (
            <li className="leather-card bg-accent text-foreground" style={steps(0)}>
              <button type="button" onClick={onScan} className="leather-strip w-full text-left font-medium outline-none focus-visible:ring-[3px] focus-visible:ring-ring focus-visible:ring-inset">
                <Scan className="size-6 shrink-0" aria-hidden /> Your first shop card goes here
              </button>
            </li>
          )}
          {cards.map((reward, i) => (
            <ShopCard key={keyOf(reward)} reward={reward} i={i} open={i === lifted} pushed={lifted >= 0 && i > lifted} onToggle={() => setOpen(i === lifted ? null : keyOf(reward))} />
          ))}
        </ul>
        <div className="leather-card leather-own" style={steps(rows)} data-pushed={lifted >= 0 || undefined}>
          <div className="flex h-[13.5cqw] items-center justify-between gap-4 px-[4cqw]">
            <Lockup className="text-[5cqw]" />
            <span className="min-w-0 truncate text-[0.95rem] font-medium">{holder}</span>
          </div>
          <Chip className="absolute top-[36%] left-[4.2cqw] w-[10.4cqw]" />
        </div>
        <div className="leather-front">
          <LitNear className="-z-1" picture="/art/wallet/leather-front.webp" surface="/art/wallet/leather-front-surface.webp" depth="/art/wallet/leather-front-depth.webp" fit={{ fit: "fill" }} reach={0.42} />
          {children}
        </div>
      </div>
    </div>
  );
}

function ShopCard({ reward, i, open, pushed, onToggle }: { reward: ShopReward; i: number; open: boolean; pushed: boolean; onToggle: () => void }) {
  const detail = useId();
  const { program, credit, stamps } = reward;
  const name = reward.merchantName ?? "A shop";
  const { card, ink } = shopLook(reward.merchantName);
  const ready = !isZero(credit);
  const places = program?.kind === "STAMPS" ? stampsNeeded(program) : 0;
  const left = places - stamps;
  const ends = reward.expiresAt && (ready || stamps > 0) ? endsText(reward.expiresAt, new Date()) : null;
  return (
    <li className="leather-card" data-pushed={pushed || undefined} style={{ ...steps(i), background: card, color: ink }}>
      <button
        type="button"
        aria-expanded={open}
        aria-controls={detail}
        onClick={onToggle}
        className="leather-strip w-full rounded-t-[inherit] text-left outline-none focus-visible:ring-[3px] focus-visible:ring-current focus-visible:ring-inset"
      >
        <ShopMark name={reward.merchantName} className="size-8 text-lg" />
        <span className="min-w-0 flex-1 truncate text-[1.05rem] font-semibold tracking-tight">{name}</span>
        {ready || !places ? (
          <span className="tabular shrink-0 text-[1.05rem] font-semibold">
            {formatMoney(credit)}
            <span className="sr-only">{ready ? " to spend here" : " so far"}</span>
          </span>
        ) : (
          <span className="flex shrink-0 gap-1">
            <span className="sr-only">{`${stamps} of ${places} stamps`}</span>
            <span aria-hidden className="tabular hidden text-[1.05rem] font-semibold big-text:inline">{`${stamps}/${places}`}</span>
            {Array.from({ length: places }, (_, place) => (
              <span key={place} aria-hidden className={cn("big-text:hidden h-[0.95rem] rounded-[3px]", places > 9 ? "w-[0.4rem]" : "w-[0.7rem]", place < stamps ? "bg-current" : "opacity-45 ring-[1.5px] ring-current ring-inset")} />
            ))}
          </span>
        )}
      </button>
      <div id={detail} inert={!open} className={cn("px-4 pt-0.5 transition-opacity duration-200", !open && "opacity-0")}>
        <p className="text-[0.95rem]">{program ? offerText(program) : "No longer gives rewards. Yours still counts."}</p>
        <p className="mt-0.5 text-[1.05rem] font-semibold tracking-tight text-pretty">
          {ready ? `${formatMoney(credit)} to spend here.` : places ? (left === 1 ? "One more visit fills the card." : `${left} more visits fill the card.`) : "It adds up with every visit."}
          {ends && ` ${ends}.`}
        </p>
      </div>
    </li>
  );
}
