"use client";

// What the home view says about bank money, only while there is something to say.
import { ArrowRight, X } from "@/components/icons";
import { useSyncExternalStore } from "react";
import { Button } from "@/components/ui/button";
import type { BankFunding } from "@/graphql/bank";
import type { ActivityEntry } from "@/graphql/wallet";
import { dayInWords, isZero, suggestsBank } from "@/lib/bank";
import { formatMoney } from "@/lib/money";
import { Section } from "./parts";

const DISMISSED = "jwallet:no-bank-tip";
const CHANGED = "jwallet:bank-tip";
const subscribe = (onChange: () => void) => {
  window.addEventListener(CHANGED, onChange);
  return () => window.removeEventListener(CHANGED, onChange);
};
const dismissed = () => {
  try {
    return window.localStorage.getItem(DISMISSED) !== null;
  } catch {
    return true; // Without storage it could not be sent away for good, so it does not appear.
  }
};
const dismiss = () => {
  try {
    window.localStorage.setItem(DISMISSED, "1");
  } catch {}
  window.dispatchEvent(new Event(CHANGED));
};

export type TopUpStart = { from: "bank" | "card"; amount?: string };

export function BankNews({
  bank,
  entries,
  onTopUp,
}: {
  bank: BankFunding | null;
  entries: ActivityEntry[] | null;
  onTopUp: (start: TopUpStart) => void;
}) {
  const quiet = useSyncExternalStore(subscribe, dismissed, () => true);
  if (!bank) return null;
  const owes = !isZero(bank.owed);
  const tip = !quiet && suggestsBank(entries, bank);
  if (!owes && bank.incoming.length === 0 && bank.unpaid.length === 0 && !tip) return null;

  return (
    <div className="space-y-4">
      {owes && (
        <section className="surface space-y-4 p-5" aria-label="Money you owe" data-testid="bank-owed">
          <div className="space-y-1.5">
            <h2 className="font-medium">You owe {formatMoney(bank.owed)}</h2>
            <p className="text-muted-foreground text-sm text-pretty">
              A top-up came back after you had spent part of it. Pay it back and you can send money and top up from your bank again. You can still pay
              shops by card.
            </p>
          </div>
          <Button size="lg" className="w-full" onClick={() => onTopUp({ from: "card", amount: dollars(bank.owed.amountMinor) })}>
            Pay back {formatMoney(bank.owed)}
          </Button>
        </section>
      )}
      {bank.unpaid.map((topup) => (
        <section key={topup.id} className="surface space-y-1.5 p-5 text-sm" aria-label="A top-up that did not arrive" data-testid="bank-unpaid">
          <h2 className="font-medium">Your {formatMoney(topup.amount)} top-up did not arrive</h2>
          <p className="text-muted-foreground text-pretty">
            {topup.bankName} •••• {topup.bankLast4} did not pay it, so nothing was added to your balance. Check the account, then try again or use a card.
          </p>
        </section>
      ))}
      {bank.incoming.length > 0 && (
        <Section title="On its way">
          <ul className="surface divide-y px-4" data-testid="bank-incoming">
            {bank.incoming.map((topup) => (
              <li key={topup.id} className="flex items-start justify-between gap-4 py-3.5 text-sm">
                <span className="min-w-0">
                  <span className="block truncate font-medium">
                    {topup.bankName} •••• {topup.bankLast4}
                  </span>
                  <span className="text-muted-foreground block text-pretty">
                    {topup.arrivesOn ? `By ${dayInWords(topup.arrivesOn)}` : "Asking your bank"}
                    {!isZero(topup.usableNow) && ` · ${formatMoney(topup.usableNow)} ready for shops`}
                  </span>
                </span>
                <span className="flex shrink-0 flex-col items-end">
                  <span className="tabular font-semibold">{formatMoney(topup.amount)}</span>
                  {topup.automatic && <span className="text-muted-foreground text-xs">Automatic</span>}
                </span>
              </li>
            ))}
          </ul>
        </Section>
      )}
      {tip && (
        <section className="surface flex items-center gap-2 py-2.5 pr-2 pl-5" aria-label="Tip" data-testid="bank-tip">
          <button type="button" className="group min-w-0 flex-1 text-left text-sm outline-none" onClick={() => onTopUp({ from: "bank" })}>
            <span className="font-medium group-hover:underline group-focus-visible:underline">
              Top up from your bank next time <ArrowRight className="inline size-4" aria-hidden />
            </span>
            <span className="text-muted-foreground block text-pretty">Free, and it can refill by itself when you run low.</span>
          </button>
          <Button variant="ghost" size="icon" aria-label="Do not show this again" onClick={dismiss}>
            <X />
          </Button>
        </section>
      )}
    </div>
  );
}

const dollars = (minor: string) => `${minor.padStart(3, "0").slice(0, -2)}.${minor.padStart(3, "0").slice(-2)}`;
