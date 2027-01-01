"use client";

import { Award } from "@/components/icons";
import { Switch } from "@/components/ui/switch";
import type { OrderReward, RewardOutcome, RewardProgram } from "@/graphql/rewards";
import { formatMoney, type Money } from "@/lib/money";
import { earning, earningText, isZero, offerText, outcomeText, outcomeWords, stampsNeeded } from "@/lib/rewards";
import { shopBits, shopColours, ShopPanel } from "./ShopPanel";
import { StampCard } from "./StampCard";
import { Stamping } from "./Stamping";

const STRIP = "space-y-4 px-5 py-5 @md:px-7 @3xl:px-9 @3xl:py-6";

// Before anyone signed in: what this shop gives back, in its own colours along the bottom of the amount.
export function RewardPreview({ name, program, paying }: { name: string | null; program: RewardProgram; paying: Money }) {
  return (
    <div className={STRIP} style={shopColours(name)} data-testid="preview-reward">
      <div className="flex items-center gap-4">
        <Award className="size-7 shrink-0" aria-hidden />
        <div className="min-w-0">
          <p className="font-semibold text-pretty">{offerText(program)}</p>
          <p className="text-muted-foreground text-pretty">{earning(program, 0, paying) ? "This one counts. Keep it once you have paid." : earningText(program, 0, paying)}</p>
        </div>
      </div>
    </div>
  );
}

// The same for someone signed in: the reward to use now, and what paying earns.
export function CheckoutReward({
  offer,
  paying,
  usable,
  using,
  onUse,
  disabled,
}: {
  offer: OrderReward;
  // What earns: what is left to pay after the reward, and the part paid ahead.
  paying: Money;
  // What the way of paying that is picked can use. Null with a split.
  usable: Money | null;
  using: boolean;
  // Missing when the balance cannot cover the order without the reward.
  onUse?: (use: boolean) => void;
  disabled: boolean;
}) {
  const { shop } = offer;
  const { program } = shop;
  const card = program?.kind === "STAMPS" && program.every ? program.every : null;
  const ready = !isZero(offer.usable);
  if (!ready && !program) return null;
  const counts = program !== null && earning(program, shop.stamps, paying) !== null;
  return (
    <section aria-label="Rewards" className={STRIP} style={shopColours(shop.merchantName)} data-testid="checkout-reward">
      {ready && (
        <div className="flex items-center gap-4">
          <Award className="size-7 shrink-0" aria-hidden />
          <div className="min-w-0 flex-1">
            <p className="font-semibold" id="use-reward">
              {usable ? "Use your reward" : `You have ${formatMoney(offer.usable)} to spend here`}
            </p>
            <p className="text-muted-foreground text-pretty">{usable ? `${formatMoney(usable)} off this order` : "It works when one thing pays for it all: your balance or a card."}</p>
          </div>
          {usable &&
            (onUse ? (
              <Switch checked={using} onCheckedChange={onUse} disabled={disabled} aria-labelledby="use-reward" />
            ) : (
              <span className="tabular font-semibold">−{formatMoney(usable)}</span>
            ))}
        </div>
      )}
      {program && !(using && isZero(paying)) && (
        <div className="flex flex-wrap items-center gap-x-5 gap-y-3">
          {card && !ready && <StampCard name={shop.merchantName} every={card} stamps={shop.stamps} next={counts} size="strip" />}
          <div className="min-w-40 flex-1">
            <p className={ready ? "text-muted-foreground" : "font-semibold text-pretty"}>{earningText(program, shop.stamps, paying)}</p>
            {!ready && <p className="text-muted-foreground text-pretty">{offerText(program)}</p>}
          </div>
        </div>
      )}
    </section>
  );
}

// After paying: the shop's card with its new stamp, or what came back.
export function RewardOutcomePanel({ name, program, outcome }: { name: string; program: RewardProgram | null; outcome: RewardOutcome }) {
  const text = outcomeText(program, outcome);
  const words = text && outcomeWords(program, outcome);
  if (!words) return <ShopPanel name={name} words="See you next time." />;
  const every = program?.kind === "STAMPS" ? program.every : null;
  const stamped = Boolean(every && program && outcome.stampsEarned > 0);
  const full = stamped && !isZero(outcome.earned);
  return (
    <ShopPanel name={name} aria-label="Rewards" words={words} line={stamped && !full ? `${outcome.stamps} of ${stampsNeeded(program!)} stamps` : offerText(program!)} data-testid="reward-outcome">
      {stamped && (
        <Stamping bits={full ? shopBits(name) : undefined}>
          <StampCard name={name} every={every!} stamps={outcome.stamps} full={full} size="large" fresh />
        </Stamping>
      )}
      <p className="text-[1.05rem] text-pretty">{stamped && !full ? offerText(program!) : text}</p>
    </ShopPanel>
  );
}
