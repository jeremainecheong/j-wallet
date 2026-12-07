"use client";

import { useCountUp } from "@/components/motion/useCountUp";
import { restMoney } from "@/lib/merchant/format";

// The merchant figure floating over the macro photo: counts up, and its trend line draws itself once.
export function CollectedWidget() {
  const shown = useCountUp(156050, { fromZero: true, ms: 1400 });
  return (
    <div className="bg-card text-card-foreground w-[min(26rem,calc(100vw-3rem))] rounded-3xl p-6 shadow-[0_30px_60px_-30px_oklch(0_0_0/0.6)] md:p-7">
      <div className="flex items-start justify-between gap-4">
        <span className="text-muted-foreground text-sm">Collected</span>
        <span className="bg-foreground text-background rounded-full px-3 py-1 text-xs font-medium">4 paid orders</span>
      </div>
      <p className="tabular mt-1 text-[2.6rem] leading-none font-semibold tracking-tight">{restMoney(shown, "usd")}</p>
      <svg viewBox="0 0 320 64" className="mt-6 h-16 w-full overflow-visible" aria-hidden>
        <path
          d="M0 52 C 30 50, 45 44, 70 46 S 115 36, 140 38 S 185 30, 210 26 S 260 22, 285 14 L 312 8"
          fill="none"
          stroke="currentColor"
          strokeWidth="2.5"
          strokeLinecap="round"
          pathLength={1}
          className="draw-line"
        />
        <circle cx="312" cy="8" r="5" fill="currentColor" className="dot-in" />
      </svg>
      <div className="text-muted-foreground mt-2 flex justify-between text-xs">
        <span>Day 1</span>
        <span>Day 12</span>
      </div>
    </div>
  );
}
