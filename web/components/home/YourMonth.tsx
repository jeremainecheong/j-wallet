"use client";

import { createContext, use, useState } from "react";
import { Rolling } from "@/components/motion/RollingMoney";
import { shortMoney } from "@/lib/billing/plans";
import { bestPlan, type Month, monthByCard, monthOn } from "@/lib/pricing";
import { USUAL_MONTH } from "./MonthSliders";

const Shared = createContext<[Month, (month: Month) => void]>([USUAL_MONTH, () => {}]);

/** The reader's own month, for everything on the page that is worked out from it. */
export function YourMonth({ children }: { children: React.ReactNode }) {
  const month = useState(USUAL_MONTH);
  return <Shared value={month}>{children}</Shared>;
}

export const useYourMonth = () => use(Shared);

/** An amount in whole dollars. */
export const whole = (minor: number) => shortMoney({ amount_minor: Math.round(minor / 100) * 100, currency: "USD" });

// The top sheet under the clip in the pricing photograph, with that month's bill printed on it. The sheet leans back and its
// left edge runs down to the left, so the lines do as well.
export function BillOnPaper() {
  const [month] = useYourMonth();
  return (
    <div
      className="absolute top-[calc(446*var(--dot))] left-[calc(1250*var(--dot))] origin-top-left text-[calc(21*var(--dot))] leading-none font-semibold"
      style={{ transform: "matrix(1, 0.083, -0.5, 0.9, 0, 0)" }}
    >
      <p>Your month, all in</p>
      <p className="font-figure mt-[0.1em] text-[calc(88*var(--dot))]">
        <Rolling text={whole(monthOn(bestPlan(month), month))} />
      </p>
      <p className="mt-[0.35em]">
        By card alone <Rolling text={whole(monthByCard(month))} />
      </p>
    </div>
  );
}
