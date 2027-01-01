"use client";

import { useId, useState } from "react";
import { Scan } from "@/components/icons";
import type { ShopReward } from "@/graphql/rewards";
import { finishFor } from "@/lib/engrave";
import { formatMoney } from "@/lib/money";
import { endsText, isZero, offerText, readyFirst, stampsNeeded, toSpend } from "@/lib/rewards";
import { cn } from "@/lib/utils";

// How many cards stand in the pocket before "See all".
const STANDING = 4;

// Card stock and the colour of what is printed on it. A stock is drawn from the shop's name, like its tile.
const STOCKS = [
  { card: "bg-linear-to-br from-[oklch(0.86_0.09_6)] to-[oklch(0.77_0.125_6)] text-[oklch(0.25_0.09_8)]", mark: "bg-[oklch(0.32_0.115_8)] text-[oklch(0.9_0.06_6)]" },
  { card: "bg-linear-to-br from-[oklch(0.985_0.01_50)] to-[oklch(0.93_0.03_30)] text-[oklch(0.27_0.09_8)]", mark: "bg-[oklch(0.52_0.18_10)] text-white" },
  { card: "bg-linear-to-br from-[oklch(0.56_0.185_12)] to-[oklch(0.46_0.165_10)] text-white", mark: "bg-[oklch(0.95_0.03_6)] text-[oklch(0.35_0.13_8)]" },
  { card: "bg-linear-to-br from-[oklch(0.3_0.07_355)] to-[oklch(0.22_0.055_355)] text-white", mark: "bg-[oklch(0.82_0.105_6)] text-[oklch(0.25_0.09_8)]" },
] as const;
const KINDS = ["silver", "pearl", "graphite", "ink"] as const;

// The stock for each card in turn, one along when its neighbour already has it, so two cards never melt into one.
function stocksFor(cards: ShopReward[]) {
  const picks: number[] = [];
  for (const { merchantName } of cards) {
    const own = KINDS.indexOf(finishFor(merchantName?.trim() || "?"));
    picks.push(own === picks.at(-1) ? (own + 1) % STOCKS.length : own);
  }
  return picks.map((i) => STOCKS[i]);
}

// The wallet as one object: a felt pocket, a loyalty card for every shop standing in it, and the balance on its front.
// The cards share the same height however many there are, so nothing moves when they arrive.
export function ShopPocket({ rewards, onScan, children }: { rewards: ShopReward[] | null; onScan?: () => void; children: React.ReactNode }) {
  const [all, setAll] = useState(false);
  const [open, setOpen] = useState<string | null>(null);
  // The one with the most to use stands at the front, against the pocket.
  const sorted = readyFirst(rewards ?? []);
  const cards = (all ? sorted : sorted.slice(0, STANDING)).reverse();
  const stocks = stocksFor(cards);
  const spend = toSpend(sorted);
  const lifted = cards.length > 1 ? cards.findIndex((card) => keyOf(card) === open) : -1;
  const rows = Math.max(cards.length, STANDING);

  return (
    <div className="pocket [--peek:3rem] big-text:[--peek:4.5rem] md:[--peek:3.5rem]">
      <div className="flex min-h-11 items-end justify-between gap-3 px-3 pb-3 md:px-4">
        <div className="min-w-0">
          <h2 id="your-shops" className="font-display text-[1.35rem] leading-tight">
            Your shops
          </h2>
          <p className="text-muted-foreground mt-0.5 text-sm text-pretty" data-testid="to-spend">
            {spend ? `${formatMoney(spend.total)} to spend at ${spend.shops === 1 ? "one of them" : `${spend.shops} of them`}` : "Every visit counts, whichever way you pay."}
          </p>
        </div>
        {sorted.length > STANDING && (
          <button
            type="button"
            onClick={() => setAll(!all)}
            className="hover:bg-primary/8 focus-visible:ring-ring/50 -mr-2 min-h-11 shrink-0 rounded-xl px-3 text-sm font-medium outline-none focus-visible:ring-[3px]"
          >
            {all ? "Show less" : `See all ${sorted.length}`}
          </button>
        )}
      </div>

      <div className="relative">
        {/* The inside of the pocket, behind the cards. */}
        <span aria-hidden className="pocket-back absolute inset-x-0 top-[calc(var(--rows)*var(--peek)-1.4rem)] bottom-8 rounded-t-[2rem]" style={{ "--rows": rows } as React.CSSProperties} />
        <ul
          data-testid="shop-rewards"
          aria-labelledby="your-shops"
          className="ease-out-expo relative mx-3 transition-[height] duration-[420ms] motion-reduce:transition-none md:mx-4"
          style={{ height: `calc(var(--peek) * ${rows}${lifted < 0 ? "" : " + var(--more)"})`, "--more": `max(0px, 12.5rem - var(--peek) * ${rows / Math.max(cards.length, 1)})` } as React.CSSProperties}
        >
          {cards.map((reward, i) => (
            <StandingCard
              key={keyOf(reward)}
              reward={reward}
              stock={stocks[i]}
              i={i}
              step={rows / cards.length}
              pushed={lifted >= 0 && i > lifted}
              // Alone in the pocket there is room for all of it.
              state={cards.length === 1 ? "alone" : i === lifted ? "open" : "closed"}
              onToggle={() => setOpen(i === lifted ? null : keyOf(reward))}
            />
          ))}
          {rewards?.length === 0 && (
            <li className="h-full pb-6">
              <button
                type="button"
                onClick={onScan}
                className="border-primary/35 hover:bg-primary/5 focus-visible:ring-ring/50 flex h-full w-full flex-col items-center justify-center gap-2 rounded-[1.35rem] border-[1.5px] border-dashed text-sm font-medium outline-none focus-visible:ring-[3px]"
              >
                <Scan className="size-6" aria-hidden />
                Your first shop card goes here
              </button>
            </li>
          )}
        </ul>
        <div className="pocket-front relative z-20 -mt-(--sag) text-white">
          <span aria-hidden className="pocket-face absolute inset-0 rounded-b-[2.25rem]" />
          <Seam />
          <div className="relative px-5 pt-[calc(var(--sag)+1.6rem)] pb-7 md:px-8 md:pb-8">{children}</div>
        </div>
      </div>
    </div>
  );
}

const keyOf = ({ merchantId, credit }: ShopReward) => `${merchantId}${credit.currency}`;

function StandingCard({
  reward,
  stock,
  i,
  step,
  pushed,
  state,
  onToggle,
}: {
  reward: ShopReward;
  stock: (typeof STOCKS)[number];
  i: number;
  step: number;
  pushed: boolean;
  state: "alone" | "open" | "closed";
  onToggle: () => void;
}) {
  const detail = useId();
  const { program, credit, stamps } = reward;
  const name = reward.merchantName ?? "A shop";
  const ready = !isZero(credit);
  const card = program?.kind === "STAMPS";
  const places = card ? stampsNeeded(program) : 0;
  const left = places - stamps;
  const ends = ready || stamps > 0 ? endsText(reward.expiresAt, new Date()) : null;
  const shown = state !== "closed";
  const top = (
    <>
      <span aria-hidden className={cn("font-display grid size-7 shrink-0 place-items-center rounded-lg text-[0.95rem] leading-none md:size-8 md:text-lg", stock.mark)}>
        {name.charAt(0).toUpperCase()}
      </span>
      <span className="min-w-0 flex-1 truncate font-semibold tracking-tight">{name}</span>
      {ready || !card ? (
        <span className="shrink-0 text-sm">
          <span className="tabular text-base font-semibold">{formatMoney(credit)}</span>
          <span className="sr-only">{ready ? " to spend here" : " so far"}</span>
        </span>
      ) : (
        <span className="flex shrink-0 gap-[3px]">
          <span className="sr-only">{`${stamps} of ${places} stamps`}</span>
          {Array.from({ length: places }, (_, place) => (
            <span key={place} aria-hidden className={cn("h-3 w-[7px] rounded-[2px]", place < stamps ? "bg-current" : "ring-1 ring-current/40 ring-inset")} />
          ))}
        </span>
      )}
    </>
  );
  const row = "flex h-(--peek) w-full items-center gap-3 px-4 text-left";
  return (
    <li
      className={cn(
        "card-in ease-out-expo absolute inset-x-0 h-[calc(max(var(--peek)*4,12.5rem)+3rem)] overflow-hidden rounded-[1.35rem] shadow-[0_-10px_24px_-14px_oklch(0.2_0.08_8/0.55),inset_0_1px_0_oklch(1_0_0/0.45)] transition-transform duration-[420ms] motion-reduce:transition-none",
        stock.card,
      )}
      style={{ top: `calc(var(--peek) * ${i * step})`, transform: pushed ? "translateY(var(--more))" : undefined, "--i": i } as React.CSSProperties}
    >
      {state === "alone" ? (
        <div className={row}>{top}</div>
      ) : (
        <button type="button" aria-expanded={shown} aria-controls={detail} onClick={onToggle} className={cn(row, "rounded-[1.35rem] outline-none focus-visible:ring-[3px] focus-visible:ring-current/60 focus-visible:ring-inset")}>
          {top}
        </button>
      )}
      <div id={detail} inert={!shown} className={cn("px-4 transition-opacity duration-300", !shown && step < 1.8 && "opacity-0")}>
        <p className="text-sm text-pretty opacity-85">{program ? offerText(program) : "No longer gives rewards. Yours still counts."}</p>
        {card && (
          <span aria-hidden className="mt-3 flex gap-1.5">
            {Array.from({ length: places }, (_, place) => (
              <span
                key={place}
                className={cn(
                  "grid h-10 max-w-9 flex-1 place-items-center rounded-md text-sm font-semibold",
                  place < stamps ? stock.mark : "ring-[1.5px] ring-current/30 ring-inset",
                )}
              >
                {place < stamps && name.charAt(0).toUpperCase()}
              </span>
            ))}
          </span>
        )}
        <p className="mt-3 text-sm font-medium text-pretty">
          {ready ? `${formatMoney(credit)} to spend here.` : card ? (left === 1 ? "One more visit fills the card." : `${left} more visits fill the card.`) : "It adds up with every visit."}
          {ends && ` ${ends}.`}
        </p>
      </div>
    </li>
  );
}

// The thread that holds the pocket: one line under its curved edge, one round its sides.
function Seam() {
  const thread = { fill: "none", stroke: "oklch(0.86 0.09 6)", strokeOpacity: 0.6, strokeWidth: 1.5, strokeDasharray: "7 5", strokeLinecap: "round" } as const;
  return (
    <>
      <svg aria-hidden viewBox="0 0 100 100" preserveAspectRatio="none" fill="none" className="absolute inset-x-0 top-0 h-(--sag) w-full overflow-visible">
        <path d="M0 0C18 62 39 100 61 100C76 100 88 87 100 62" stroke="oklch(0.86 0.09 6)" strokeOpacity="0.55" strokeWidth="1.5" vectorEffect="non-scaling-stroke" />
      </svg>
      <svg aria-hidden viewBox="0 0 100 100" preserveAspectRatio="none" className="absolute inset-x-3 top-3 h-(--sag) w-[calc(100%-1.5rem)] overflow-visible">
        <path d="M0 8C18 62 39 100 61 100C76 100 88 87 100 66" vectorEffect="non-scaling-stroke" {...thread} />
      </svg>
      <svg aria-hidden className="absolute inset-0 size-full [clip-path:inset(calc(var(--sag)+0.6rem)_0_0_0)]">
        <rect x="12" y="-40" rx="26" className="h-[calc(100%+28px)] w-[calc(100%-24px)]" {...thread} />
      </svg>
    </>
  );
}
