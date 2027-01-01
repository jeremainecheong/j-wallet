import { Clock, RefreshCw } from "@/components/icons";
import { asOf, type LastBalance } from "@/lib/app/lastBalance";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";

export const BALANCE_TYPE = "mt-0.5 text-[3.9rem] big-text:text-[14vw] leading-none font-semibold tracking-[-0.05em] sm:text-[4.75rem]";

// The balance this phone saw last, in the balance's place and size on the pocket. It says it is old twice, in words, and is
// dimmer than the real one.
export function LastKnown({ balance, waiting = true }: { balance: LastBalance; waiting?: boolean }) {
  return (
    <section aria-label="Last known balance" data-testid="last-known" className="text-white/70">
      <p className="flex h-9 items-center">Last known balance</p>
      <p className={cn("tabular", BALANCE_TYPE)}>{formatMoney(balance.available)}</p>
      <p className="mt-3 flex items-center gap-2 text-sm">
        {waiting ? <RefreshCw className="size-4 animate-spin" aria-hidden /> : <Clock className="size-4" aria-hidden />}
        {waiting ? `From ${asOf(balance.at)}. Checking for changes…` : `From ${asOf(balance.at)}. It may have changed since.`}
      </p>
    </section>
  );
}
