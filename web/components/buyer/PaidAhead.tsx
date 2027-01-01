"use client";

import { Gift, X } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";
import { afterReward, isZero } from "@/lib/rewards";
import { formatMoney, type Money } from "@/lib/money";

// At checkout: money the buyer has already paid this shop, by a gift card or a deal. It goes first unless they keep it.
// Without an account it is only the gift cards they typed, which come off again.
export function PaidAhead({
  credit,
  covers,
  using,
  onUse,
  onRemove,
  disabled,
}: {
  credit: Money;
  // What it takes off this order.
  covers: Money;
  using: boolean;
  onUse: (use: boolean) => void;
  // Set for a guest, in place of the switch.
  onRemove?: () => void;
  disabled: boolean;
}) {
  const left = afterReward(credit, covers);
  const rest = isZero(left) ? "That is all of it." : `${formatMoney(left)} stays for next time.`;
  if (onRemove) {
    return (
      <section aria-label="Gift card" role="status" className="bg-vault flex items-center gap-3 rounded-[0.875rem] py-3 pr-2 pl-4" data-testid="paid-ahead">
        <Gift className="size-5 shrink-0" aria-hidden />
        <p className="min-w-0 flex-1 text-sm">
          <span className="block font-medium">Gift card</span>
          <span className="text-muted-foreground block">
            {formatMoney(covers)} off now. {rest}
          </span>
        </p>
        <Button type="button" variant="ghost" size="icon" className="size-11 rounded-full" disabled={disabled} aria-label="Remove the gift card" onClick={onRemove}>
          <X />
        </Button>
      </section>
    );
  }
  return (
    <section aria-label="Paid ahead" className="bg-vault flex items-center gap-3 rounded-[0.875rem] p-4" data-testid="paid-ahead">
      <Gift className="size-5 shrink-0" aria-hidden />
      <div className="min-w-0 flex-1 text-sm">
        <p className="font-medium" id="use-paid-ahead">
          Use what you paid ahead
        </p>
        <p className="text-muted-foreground">
          {using ? `${formatMoney(covers)} off now. ${rest}` : `You have ${formatMoney(credit)} to spend here.`}
        </p>
      </div>
      <Switch checked={using} onCheckedChange={onUse} disabled={disabled} aria-labelledby="use-paid-ahead" />
    </section>
  );
}
