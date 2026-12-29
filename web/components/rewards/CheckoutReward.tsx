"use client";

import { Award } from "@/components/icons";
import { Switch } from "@/components/ui/switch";
import type { OrderReward, RewardOutcome } from "@/graphql/rewards";
import { formatMoney, type Money } from "@/lib/money";
import { earning, earningText, isZero, offerText, outcomeText } from "@/lib/rewards";
import { StampCard } from "./StampCard";

// At checkout: the reward to use now, and what paying from the balance earns.
export function CheckoutReward({
  offer,
  due,
  fromBalance,
  using,
  onUse,
  disabled,
}: {
  offer: OrderReward;
  // What is left to pay after the reward.
  due: Money;
  fromBalance: boolean;
  using: boolean;
  // Missing when the balance cannot cover the order without the reward.
  onUse?: (use: boolean) => void;
  disabled: boolean;
}) {
  const { shop, usable } = offer;
  const { program } = shop;
  const card = program?.kind === "STAMPS" && program.every ? program.every : null;
  const ready = !isZero(usable);
  if (!ready && !program) return null;
  return (
    <section aria-label="Rewards" className="bg-muted/60 space-y-4 rounded-2xl p-4" data-testid="checkout-reward">
      {ready && (
        <div className="flex items-center gap-3">
          <Award className="size-5 shrink-0" aria-hidden />
          <div className="min-w-0 flex-1 text-sm">
            <p className="font-medium" id="use-reward">
              {fromBalance ? "Use your reward" : `You have ${formatMoney(usable)} to spend here`}
            </p>
            <p className="text-muted-foreground">{fromBalance ? `${formatMoney(usable)} off this order` : "It works when you pay from your balance."}</p>
          </div>
          {fromBalance &&
            (onUse ? (
              <Switch checked={using} onCheckedChange={onUse} disabled={disabled} aria-labelledby="use-reward" />
            ) : (
              <span className="tabular font-semibold">−{formatMoney(usable)}</span>
            ))}
        </div>
      )}
      {program && !(ready && (!fromBalance || (using && isZero(due)))) && (
        <div className="space-y-3">
          {!ready && (
            <p className="flex items-center gap-2 text-sm font-medium">
              <Award className="size-5 shrink-0" aria-hidden /> {offerText(program)}
            </p>
          )}
          {card && !ready && <StampCard name={shop.merchantName} every={card} stamps={shop.stamps} next={fromBalance && earning(program, shop.stamps, due) !== null} />}
          <p className="text-muted-foreground text-sm">
            {fromBalance ? earningText(program, shop.stamps, due) : "Pay from your jwallet balance to earn it."}
          </p>
        </div>
      )}
    </section>
  );
}

// After paying: the card with its new stamp, or what came back.
export function RewardOutcomePanel({ offer, outcome }: { offer: OrderReward | null; outcome: RewardOutcome }) {
  const program = offer?.shop.program ?? null;
  const text = outcomeText(program, outcome);
  if (!text) return null;
  const every = program?.kind === "STAMPS" ? program.every : null;
  const full = outcome.stampsEarned > 0 && !isZero(outcome.earned);
  return (
    <section aria-label="Rewards" className="surface rise-in mb-8 space-y-4 p-5 text-left" style={{ "--i": 9 } as React.CSSProperties} data-testid="reward-outcome">
      {every && outcome.stampsEarned > 0 && <StampCard name={offer?.shop.merchantName ?? null} every={every} stamps={outcome.stamps} full={full} />}
      <p className="flex items-center gap-2.5 text-sm font-medium text-pretty">
        <Award className="size-5 shrink-0" aria-hidden /> {text}
      </p>
    </section>
  );
}
