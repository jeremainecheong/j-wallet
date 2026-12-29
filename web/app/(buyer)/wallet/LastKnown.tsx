import { Clock, RefreshCw } from "@/components/icons";
import { LogoMark } from "@/components/shell/Logo";
import { asOf, type LastBalance } from "@/lib/app/lastBalance";
import { formatMoney } from "@/lib/money";

// The balance this phone saw last, in the balance card's place and size. It says it is old twice, in words, and is
// dimmer than the real one.
export function LastKnown({ balance, waiting = true }: { balance: LastBalance; waiting?: boolean }) {
  return (
    <section
      aria-label="Last known balance"
      data-testid="last-known"
      className="bg-brand ring-foil relative isolate min-h-[12.9rem] overflow-hidden rounded-[2rem] px-6 pt-5 pb-6 text-white"
    >
      <p className="flex h-9 items-center gap-2 text-sm font-medium text-white/80">
        <LogoMark className="size-6 shadow-md" /> Last known balance
      </p>
      <p className="tabular mt-6 text-[3.1rem] big-text:text-[12vw] leading-none font-semibold tracking-[-0.035em] text-white/70">{formatMoney(balance.available)}</p>
      <p className="mt-7 flex items-center gap-2 text-sm text-white/80">
        {waiting ? <RefreshCw className="size-4 animate-spin" aria-hidden /> : <Clock className="size-4" aria-hidden />}
        {waiting ? `From ${asOf(balance.at)}. Checking for changes…` : `From ${asOf(balance.at)}. It may have changed since.`}
      </p>
    </section>
  );
}
