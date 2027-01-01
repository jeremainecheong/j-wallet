"use client";

import Link from "next/link";
import { useState } from "react";
import { ArrowRight } from "@/components/icons";
import { RollingMoney } from "@/components/motion/RollingMoney";
import type { RewardProgram } from "@/graphql/rewards";
import { formatMoney } from "@/lib/money";
import { PRICE_LIST, TYPICAL_CARD } from "@/lib/pricing";
import { ordinal, roundCost } from "@/lib/rewards";
import { cn } from "@/lib/utils";

const SALES = [500, 800, 1_500, 2_500, 4_000, 6_000];
const EVERY = [6, 8, 10, 12];
const usd = (minor: number) => ({ amountMinor: String(minor), currency: "USD" });
const text = (minor: number) => formatMoney(usd(minor));

// What the free visit costs the shop, in its own numbers: a round of the card, the one it gives away, and the card fees it
// did not pay on the others. When the fees do not cover it, it says what is left. The sums come out of a printer as a
// receipt, and a new one is printed when a number changes.
export function FreeOne() {
  const [sale, setSale] = useState(800);
  const [every, setEvery] = useState(10);
  const program: RewardProgram = { kind: "STAMPS", every, rewardAmount: usd(sale), percentBps: null, minPurchase: usd(0), expiryMonths: 6 };
  const { sales, given, saved } = roundCost(program, sale, { card: TYPICAL_CARD, wallet: PRICE_LIST[0].rates.wallet });
  const cost = given - saved;
  return (
    <div className="grid gap-12 lg:grid-cols-[22rem_1fr] lg:gap-20">
      <div>
        <h2 className="font-display text-[2.15rem] leading-[0.97] text-balance md:text-[2.9rem]">What does the free one cost you?</h2>
        <p className="text-muted-foreground mt-5 max-w-sm text-[1.05rem] text-pretty">
          Less than you think when regulars pay from a balance. Those visits skip the card fee, and that pays for part of it. When they pay by card, the free one is all on you.
        </p>
        <Choice legend="A usual sale" options={SALES} value={sale} onChange={setSale} label={text} />
        <Choice legend="Which visit is free?" options={EVERY} value={every} onChange={setEvery} label={ordinal} />
      </div>
      <div className="@container grid content-between gap-10 xl:grid-cols-[1fr_19.5rem]">
        <div className="flex flex-col justify-between gap-10">
          <div aria-live="polite">
            <p className="text-muted-foreground text-[0.95rem]">{cost >= 0 ? `The ${ordinal(every)} one really costs you` : "You are ahead by"}</p>
            <RollingMoney amount={usd(Math.abs(cost))} className="mt-3 text-[5rem] leading-none font-figure text-[#f7e8ae] big-text:text-[22vw] md:text-[9.5rem]" />
            <p className="text-muted-foreground mt-3 max-w-xs text-sm text-pretty">for the whole round, paid from a balance, counting the free one at full price</p>
          </div>
          <Link href="/pricing" className="group inline-flex min-h-11 w-fit items-center gap-2 rounded-full font-medium underline-offset-4 hover:underline max-xl:hidden">
            See the prices <ArrowRight className="size-4" />
          </Link>
        </div>
        <div className="mx-auto w-full max-w-[19.5rem]">
          {/* The slot the paper comes out of. */}
          <div aria-hidden className="relative z-1 mx-[-0.75rem] h-4 rounded-full bg-[#0d1628] shadow-[inset_0_-2px_0_#ffffff24,0_1px_0_#ffffff2e]" />
          <div className="-mt-2 overflow-clip px-1 pb-3">
            <div key={`${sale}-${every}`} className="feed receipt-edge bg-[#fdfcf7] px-5 pt-7 pb-8 font-mono text-[0.9rem] leading-relaxed text-[#161a17] big-text:text-[0.6rem]">
              <p className="font-display text-center text-[1.45rem] leading-none">One round</p>
              <p className="mt-2 border-b border-dashed border-[#161a1759] pb-4 text-center text-[#535a54]">{every} visits at {text(sale)}</p>
              <dl className="mt-3">
                {[
                  [`${every - 1} paid visits`, text(sales - given)],
                  [`The ${ordinal(every)} one, on you`, `−${text(given)}`],
                  ["Saved on card fees", text(saved)],
                ].map(([label, amount]) => (
                  <div key={label} className="flex items-baseline justify-between gap-3 py-1">
                    <dt>{label}</dt>
                    <dd className="tabular">{amount}</dd>
                  </div>
                ))}
              </dl>
              <p className="mt-3 flex items-baseline justify-between gap-3 border-t border-dashed border-[#161a1759] pt-4 font-semibold">
                <span>{cost >= 0 ? "It costs you" : "You are ahead by"}</span>
                <span className="font-figure font-sans text-[1.5rem]">{text(Math.abs(cost))}</span>
              </p>
              <span aria-hidden className="mt-5 block h-11 bg-[repeating-linear-gradient(90deg,#161a17_0_2px,#0000_2px_5px,#161a17_5px_6px,#0000_6px_8px,#161a17_8px_12px,#0000_12px_14px,#161a17_14px_15px,#0000_15px_19px)]" />
            </div>
          </div>
        </div>
        <Link href="/pricing" className="group inline-flex min-h-11 w-fit items-center gap-2 rounded-full font-medium underline-offset-4 hover:underline xl:hidden">
          See the prices <ArrowRight className="size-4" />
        </Link>
      </div>
    </div>
  );
}

function Choice({ legend, options, value, onChange, label }: { legend: string; options: number[]; value: number; onChange: (value: number) => void; label: (value: number) => string }) {
  return (
    <fieldset className="mt-8">
      <legend className="text-[0.95rem] font-medium">{legend}</legend>
      <div className="mt-3 flex flex-wrap gap-2">
        {options.map((option) => (
          <button
            key={option}
            type="button"
            aria-pressed={option === value}
            onClick={() => onChange(option)}
            className={cn(
              "pressable tabular h-11 rounded-full px-4 text-[0.95rem] font-medium outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50",
              option === value ? "bg-foreground text-background" : "bg-secondary hover:bg-accent",
            )}
          >
            {label(option)}
          </button>
        ))}
      </div>
    </fieldset>
  );
}
