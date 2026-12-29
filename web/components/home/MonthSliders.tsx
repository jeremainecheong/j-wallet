"use client";

import { useId } from "react";
import { SALES_STEPS, shortMoney } from "@/lib/billing/plans";
import type { Month } from "@/lib/pricing";
import { cn } from "@/lib/utils";

const AVERAGES = [300, 500, 800, 1_200, 2_000, 3_500, 6_000, 10_000];
const usd = (amount_minor: number) => shortMoney({ amount_minor, currency: "USD" });

export const USUAL_MONTH: Month = { sales: 1_000_000, average: 800, balanceShare: 0.4 };

// Three questions a shop owner can answer: what you sell, what a sale is, and how much of it comes from regulars.
export function MonthSliders({ month, onChange, className }: { month: Month; onChange: (month: Month) => void; className?: string }) {
  return (
    <div className={cn("grid gap-7", className)}>
      <Slider
        label="Sales in a month"
        shown={usd(month.sales)}
        value={SALES_STEPS.indexOf(month.sales / 100)}
        max={SALES_STEPS.indexOf(100_000)}
        onChange={(step) => onChange({ ...month, sales: SALES_STEPS[step] * 100 })}
      />
      <Slider
        label="A usual sale"
        shown={usd(month.average)}
        value={AVERAGES.indexOf(month.average)}
        max={AVERAGES.length - 1}
        onChange={(step) => onChange({ ...month, average: AVERAGES[step] })}
      />
      <Slider
        label="Paid from a jwallet balance"
        shown={`${Math.round(month.balanceShare * 100)}%`}
        value={Math.round(month.balanceShare * 20)}
        max={20}
        onChange={(step) => onChange({ ...month, balanceShare: step / 20 })}
      />
    </div>
  );
}

function Slider({ label, shown, value, max, onChange }: { label: string; shown: string; value: number; max: number; onChange: (value: number) => void }) {
  const id = useId();
  return (
    <div className="grid gap-1.5">
      <label htmlFor={id} className="flex items-baseline justify-between gap-4">
        <span className="text-[0.95rem] opacity-75">{label}</span>
        <output htmlFor={id} className="tabular text-2xl font-semibold tracking-tight">
          {shown}
        </output>
      </label>
      <input
        id={id}
        type="range"
        min={0}
        max={max}
        value={value}
        onChange={(event) => onChange(Number(event.target.value))}
        aria-valuetext={shown}
        className="h-8 w-full cursor-grab accent-current active:cursor-grabbing"
      />
    </div>
  );
}
