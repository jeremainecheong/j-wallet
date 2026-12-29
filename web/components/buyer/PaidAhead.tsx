"use client";

import { Gift } from "@/components/icons";
import { Switch } from "@/components/ui/switch";
import { afterReward, isZero } from "@/lib/rewards";
import { formatMoney, type Money } from "@/lib/money";

// At checkout: money the buyer has already paid this shop, by a gift card or a deal. It goes first unless they keep it.
export function PaidAhead({
  credit,
  covers,
  using,
  onUse,
  disabled,
}: {
  credit: Money;
  // What it takes off this order.
  covers: Money;
  using: boolean;
  onUse: (use: boolean) => void;
  disabled: boolean;
}) {
  const left = afterReward(credit, covers);
  return (
    <section aria-label="Paid ahead" className="bg-muted/60 flex items-center gap-3 rounded-2xl p-4" data-testid="paid-ahead">
      <Gift className="size-5 shrink-0" aria-hidden />
      <div className="min-w-0 flex-1 text-sm">
        <p className="font-medium" id="use-paid-ahead">
          Use what you paid ahead
        </p>
        <p className="text-muted-foreground">
          {using ? `${formatMoney(covers)} off now. ${isZero(left) ? "That is all of it." : `${formatMoney(left)} stays for next time.`}` : `You have ${formatMoney(credit)} to spend here.`}
        </p>
      </div>
      <Switch checked={using} onCheckedChange={onUse} disabled={disabled} aria-labelledby="use-paid-ahead" />
    </section>
  );
}
