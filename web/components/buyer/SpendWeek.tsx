"use client";

import { useMemo, useState } from "react";
import { ShopMark } from "@/components/brand/ShopMark";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { Skeleton } from "@/components/ui/skeleton";
import type { ActivityEntry } from "@/graphql/wallet";
import { spendWeek } from "@/lib/insights";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";

// Seven days of shop payments. Tap a day to see it alone, tap it again for the whole week. Older months have a page of their own.
export function SpendWeek({ entries, hasOlder, currency, onMonths }: { entries: ActivityEntry[] | null; hasOlder: boolean; currency: string; onMonths: () => void }) {
  const [now] = useState(() => new Date());
  const [picked, setPicked] = useState<string | null>(null);
  const week = useMemo(() => entries && spendWeek(entries, hasOlder, now), [entries, hasOlder, now]);
  if (!week) return <Skeleton className="h-[17.5rem] rounded-3xl" />;

  const money = (minor: bigint) => ({ amountMinor: minor.toString(), currency });
  const day = week.days.find((d) => d.key === picked);
  const most = week.days.reduce((max, d) => (d.spentMinor > max ? d.spentMinor : max), BigInt(1));
  const total = week.totalMinor > BigInt(0);
  return (
    <section className="surface flex h-[17.5rem] big-text:h-auto flex-col p-5" aria-label="Spending in the last 7 days">
      <div className="flex items-start justify-between gap-4 big-text:flex-col">
        <div>
          <p className="text-muted-foreground text-sm">{day ? `Spent ${day.long === "Today" || day.long === "Yesterday" ? day.long.toLowerCase() : `on ${day.long}`}` : "Spent in the last 7 days"}</p>
          <RollingMoney amount={money(day ? day.spentMinor : week.totalMinor)} className="mt-1.5 text-[2rem] leading-none font-semibold tracking-tight" />
        </div>
        {week.topShop && (
          <div className="flex min-w-0 items-center gap-2 text-right">
            <span className="min-w-0 text-sm">
              <span className="text-muted-foreground block text-xs">Most at</span>
              <span className="block max-w-36 truncate font-medium">{week.topShop}</span>
            </span>
            <ShopMark name={week.topShop} className="size-9" />
          </div>
        )}
      </div>
      <div className="mt-auto grid grid-cols-7 gap-2 pt-4">
        {week.days.map((d, i) => {
          const share = Number((d.spentMinor * BigInt(1000)) / most) / 10;
          const on = picked === d.key;
          return (
            <button
              key={d.key}
              type="button"
              aria-pressed={on}
              aria-label={`${d.long}, ${formatMoney(money(d.spentMinor))}`}
              onClick={() => setPicked(on ? null : d.key)}
              className="focus-visible:ring-ring/50 group flex flex-col items-center gap-2 rounded-xl outline-none focus-visible:ring-[3px]"
            >
              <span className="bg-primary/5 relative h-24 w-full overflow-hidden rounded-xl">
                <span
                  className={cn(
                    "bar-in absolute inset-0 rounded-xl transition-colors duration-200",
                    on || (!day && i === 6) ? "bg-primary" : "bg-primary/30 group-hover:bg-primary/50 dark:bg-primary/55 dark:group-hover:bg-primary/75",
                  )}
                  style={{ "--fill": `${100 - Math.max(share, d.spentMinor > BigInt(0) ? 8 : 0)}%`, "--i": i } as React.CSSProperties}
                />
              </span>
              <span className={cn("text-xs", on || (!day && i === 6) ? "font-semibold" : "text-muted-foreground")}>{d.label}</span>
            </button>
          );
        })}
      </div>
      <div className="mt-2 flex min-h-6 items-center justify-between gap-3 text-xs big-text:flex-wrap">
        <p className="text-muted-foreground">{!week.complete ? "Counts your latest 50 movements only." : !total && "Pay a shop and it shows up here."}</p>
        <button type="button" onClick={onMonths} className="focus-visible:ring-ring/50 -my-2 inline-flex min-h-9 shrink-0 items-center rounded-md font-medium underline-offset-4 outline-none hover:underline focus-visible:ring-[3px]">
          Months and budgets
        </button>
      </div>
    </section>
  );
}
