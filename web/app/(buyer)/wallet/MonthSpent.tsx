import { ArrowRight } from "@/components/icons";
import { ShopMark } from "@/components/brand/ShopMark";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { ShopSpending } from "@/graphql/spending";
import { formatMoney } from "@/lib/money";
import { shopLook } from "@/lib/shopLook";
import { monthName } from "@/lib/spending";
import { useSpending } from "./useSpending";

const SHOWN = 5;

// What this month went on: the sum in words, then a bar for each shop in the colour of its card.
export function MonthSpent({ currency, version, onMonths }: { currency: string; version: number; onMonths: () => void }) {
  const { spending, failed } = useSpending(currency, version);
  if (!spending) return failed ? null : <Skeleton className="mt-3 h-64 rounded-[1.25rem]" />;
  const month = spending.months.at(-1);
  if (!month) return null;
  const spent = month.amount.amountMinor !== "0";
  const more = month.shops.length - SHOWN;
  return (
    <section aria-label={`Spent in ${monthName(month.month)}`} className="mt-3">
      <p className="font-display text-[2.75rem] leading-[1.04] text-balance md:text-[3.25rem]">
        {spent ? (
          <>
            You spent <span className="tabular tracking-[-0.045em]">{formatMoney(month.amount)}</span> in {monthName(month.month)}
          </>
        ) : (
          `Nothing spent in ${monthName(month.month)} yet`
        )}
      </p>
      {spent && <ShopBars shops={month.shops.slice(0, SHOWN)} />}
      <Button variant="link" className="mt-5 h-auto p-0 text-[0.95rem] has-[>svg]:px-0" onClick={onMonths}>
        {more > 0 ? `${more} more ${more === 1 ? "shop" : "shops"}, and every month` : "See every month"} <ArrowRight />
      </Button>
    </section>
  );
}

// The edge of each shop's card, as long as what was spent there.
function ShopBars({ shops }: { shops: ShopSpending[] }) {
  const most = shops.reduce((max, { amount }) => Math.max(max, Number(amount.amountMinor)), 1);
  return (
    <ul className="mt-7 space-y-4">
      {shops.map(({ merchantId, merchantName, amount }) => {
        const { card, ink } = shopLook(merchantName);
        return (
          <li key={merchantId} className="flex items-center gap-3">
            <ShopMark name={merchantName} className="size-9" />
            <div className="min-w-0 flex-1">
              <p className="flex justify-between gap-3 text-[0.95rem] big-text:flex-col">
                <span className="truncate font-medium">{merchantName}</span>
                <span className="tabular">{formatMoney(amount)}</span>
              </p>
              <span
                aria-hidden
                className="bar-grow mt-1.5 block h-2.5 rounded-[3px]"
                style={{ width: `${Math.max(4, (Number(amount.amountMinor) / most) * 100)}%`, background: card, boxShadow: `inset 0 0 0 1px color-mix(in srgb, ${ink} 24%, ${card})` }}
              />
            </div>
          </li>
        );
      })}
    </ul>
  );
}
