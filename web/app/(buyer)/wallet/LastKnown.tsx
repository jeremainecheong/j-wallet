import { Clock, RefreshCw } from "@/components/icons";
import { asOf, type LastBalance } from "@/lib/app/lastBalance";
import { formatMoney, type Money } from "@/lib/money";
import { cn } from "@/lib/utils";

// As large as the leather has room for, measured from the wallet's own width.
export const balanceType = (money: Money) =>
  cn("font-semibold tracking-[-0.055em]", formatMoney(money).length > 10 ? "text-[12.5cqw]" : "text-[16.6cqw]", "leading-none");

// The balance this phone saw last, in the balance's place and size on the leather. It says it is old twice, in words, and is
// dimmer than the real one.
export function LastKnown({ balance, waiting = true }: { balance: LastBalance; waiting?: boolean }) {
  return (
    <section aria-label="Last known balance" data-testid="last-known" className="text-white/75">
      <p className="flex min-h-9 items-center text-[0.95rem]">Last known balance</p>
      <p className={cn("tabular", balanceType(balance.available))}>{formatMoney(balance.available)}</p>
      <p className="mt-1.5 flex items-center gap-2 text-sm">
        {waiting ? <RefreshCw className="size-4 animate-spin" aria-hidden /> : <Clock className="size-4" aria-hidden />}
        {waiting ? `From ${asOf(balance.at)}. Checking for changes…` : `From ${asOf(balance.at)}. It may have changed since.`}
      </p>
    </section>
  );
}
