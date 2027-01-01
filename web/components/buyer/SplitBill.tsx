import { Coin } from "@/components/brand/Coin";
import type { MoneyAsk } from "@/graphql/requests";
import { personLabel } from "@/lib/insights";
import { formatMoney } from "@/lib/money";
import { askTitle } from "@/lib/split";
import { cn } from "@/lib/utils";

// A bill that was split, on paper: a strip for everyone who was asked, and whoever paid has torn theirs off. The list beside it
// says the same in words.
export function SplitBill({ ask, className }: { ask: MoneyAsk; className?: string }) {
  const shares = ask.shares.filter(({ status }) => ["OPEN", "PAID", "SETTLED"].includes(status)).slice(0, 5);
  const everyone = shares.map(({ email }) => email);
  return (
    <div aria-hidden className={cn("w-64 text-[#161a17] drop-shadow-[0_16px_14px_#161a1726]", className)}>
      <div className="rounded-t-[0.5rem] bg-[#fdfdfb] px-5 pt-5 pb-4">
        <p className="truncate font-semibold">{askTitle(ask)}</p>
        <p className="mt-2 font-figure text-[2.1rem] leading-none">{formatMoney(ask.total)}</p>
      </div>
      {shares.map(({ id, email, amount, status }, i) => {
        const paid = status !== "OPEN";
        return (
          <div
            key={id}
            className={cn("flex items-center gap-3 border-t border-dashed border-[#161a1740] bg-[#fdfdfb] px-5 py-3 transition-transform duration-500 motion-reduce:transition-none", i === shares.length - 1 && "rounded-b-[0.5rem]")}
            style={{ transform: paid ? `translate(${18 + i * 5}px, ${2 + i}px) rotate(${i % 2 ? 2.4 : 1.4}deg)` : undefined }}
          >
            <Coin name={email} className="size-8 text-sm" />
            <span className="min-w-0 flex-1 truncate text-sm">{personLabel(email, everyone)}</span>
            {paid ? (
              <span className="stamp rubber rounded-[0.3rem] border-2 border-current px-1.5 pt-0.5 pb-1 font-display text-sm leading-none text-[#33603f] uppercase">Paid</span>
            ) : (
              <span className="tabular text-sm font-semibold">{formatMoney(amount)}</span>
            )}
          </div>
        );
      })}
    </div>
  );
}
