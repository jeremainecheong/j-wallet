"use client";

import Link from "next/link";
import { useState } from "react";
import { toast } from "sonner";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { SWITCH_SUBSCRIPTION_MUTATION, type Subscription, type SubscriptionAnswer, type SubscriptionBuyer, type SubscriptionSwitch, type SwitchSubscriptionInput } from "@/graphql/subscriptions";
import { graphql } from "@/lib/graphql";
import { includesText } from "@/lib/includes";
import { covers, formatMoney } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { dayText, includesOf, periodOf, planPrice, switchText, type When } from "@/lib/subscriptions";
import { cn } from "@/lib/utils";
import { TILE_ON } from "../../checkout/[orderId]/parts";
import { MoveError } from "../../wallet/parts";
import { useIdempotencyKey } from "../../wallet/useIdempotencyKey";

const CHOICE = "has-focus-visible:ring-ring/50 flex min-h-16 cursor-pointer items-center justify-between gap-4 rounded-[0.875rem] border border-input px-4 py-3 transition-colors has-focus-visible:ring-[3px]";
const chosen = (on: boolean) => cn(CHOICE, on ? TILE_ON : "hover:bg-muted");

// Another plan of the same shop: which, when, and exactly what that costs, all before the button.
export function SwitchDialog({
  sub,
  switches,
  viewer,
  disabled,
  onSwitched,
  onStale,
}: {
  sub: Subscription;
  switches: SubscriptionSwitch[];
  viewer: SubscriptionBuyer;
  disabled: boolean;
  onSwitched: (answer: SubscriptionAnswer) => void;
  onStale: () => void;
}) {
  const [open, setOpen] = useState(false);
  const [picked, setPicked] = useState<string | null>(null);
  const [wanted, setWanted] = useState<When | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const keys = useIdempotencyKey();
  const target = switches.find(({ plan }) => plan.id === picked) ?? switches[0];
  if (!target) return null;

  const { plan, now, laterAt } = target;
  const today = new Date();
  const later = dayText(laterAt, today);
  const free = now !== null && isZero(now.dueToday);
  // More for more money starts today, less waits until what is paid for is used up, unless they say otherwise.
  const usual: When = now && (free || Number(plan.price.amountMinor) > Number(sub.plan.price.amountMinor)) ? "NOW" : "PERIOD_END";
  const when: When = now === null ? "PERIOD_END" : free ? "NOW" : (wanted ?? usual);
  const paysToday = when === "NOW" && now && !free ? now.dueToday : null;
  const short = paysToday !== null && sub.payWith === "WALLET" && !sub.cardId && !covers(viewer.wallet.available, paysToday);

  async function move() {
    setBusy(true);
    setError(null);
    try {
      const input = { id: sub.id, planId: plan.id, when, dueTodayMinor: paysToday?.amountMinor ?? "0" };
      const { switchSubscription: answer } = await graphql<{ switchSubscription: SubscriptionAnswer }, { input: SwitchSubscriptionInput }>(SWITCH_SUBSCRIPTION_MUTATION, {
        input: { ...input, idempotencyKey: keys.keyFor(JSON.stringify(input)) },
      });
      const [refusal] = answer.errors;
      keys.answered(refusal?.code);
      if (!answer.subscription) {
        // A day has passed, or the shop changed something: show the new amount, never charge it unseen.
        if (refusal?.code === "OFFER_CHANGED") onStale();
        return setError(refusal?.message ?? "That did not go through.");
      }
      setOpen(false);
      if (!answer.paymentAttempt) toast.success(when === "NOW" ? `You are on ${plan.name}` : `${plan.name} begins on ${later}`);
      onSwitched(answer);
    } catch (reason) {
      setError(keys.unanswered(reason));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        if (busy) return;
        setError(null);
        setOpen(next);
      }}
    >
      <DialogTrigger asChild>
        <Button variant="outline" size="xl" disabled={disabled}>
          Switch plan
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Switch plan</DialogTitle>
          <DialogDescription>
            You have {sub.plan.name}, {planPrice(sub.plan)}.
          </DialogDescription>
        </DialogHeader>
        <fieldset className="grid grid-cols-1 gap-2" disabled={busy}>
          <legend className="sr-only">Switch to</legend>
          {switches.map(({ plan: other }) => {
            const includes = includesOf(other);
            const what = includes ? includesText(includes, periodOf(other)) : other.description;
            return (
              <label key={other.id} className={chosen(other.id === plan.id)}>
                <input type="radio" name="plan" className="sr-only" checked={other.id === plan.id} onChange={() => setPicked(other.id)} />
                <span className="min-w-0">
                  <span className="block font-medium break-words">{other.name}</span>
                  {what && <span className="text-muted-foreground line-clamp-2">{what}</span>}
                </span>
                <span className="tabular shrink-0 text-right font-medium">{planPrice(other)}</span>
              </label>
            );
          })}
        </fieldset>
        {now && !free && (
          <fieldset className="grid grid-cols-2 gap-2" disabled={busy}>
            <legend className="mb-2 text-sm font-medium">When</legend>
            {(
              [
                { value: "NOW", label: "Today" },
                { value: "PERIOD_END", label: later },
              ] as const
            ).map(({ value, label }) => (
              <label key={value} className={cn(chosen(when === value), "min-h-12 justify-center text-center font-medium")}>
                <input type="radio" name="when" className="sr-only" checked={when === value} onChange={() => setWanted(value)} />
                {label}
              </label>
            ))}
          </fieldset>
        )}
        {paysToday && now && (
          <dl className="tabular grid gap-1.5 text-sm" data-testid="switch-sum">
            <Line label={plan.name} value={formatMoney(plan.price)} />
            {!isZero(now.credit) && <Line label={`Not used of ${sub.plan.name}`} value={`−${formatMoney(now.credit)}`} />}
            <div className="mt-1 flex justify-between gap-4 border-t pt-2.5 text-base font-semibold">
              <dt>Today</dt>
              <dd>{formatMoney(paysToday)}</dd>
            </div>
          </dl>
        )}
        <p className="text-muted-foreground text-sm text-pretty" aria-live="polite" data-testid="switch-terms">
          {switchText(sub, target, when, today)}
        </p>
        {short && (
          <p className="text-sm">
            Your balance is {formatMoney(viewer.wallet.available)}.{" "}
            <Link href="/wallet" className="font-medium underline underline-offset-4">
              Top up
            </Link>{" "}
            or change how you pay first.
          </p>
        )}
        <MoveError message={error} />
        <DialogFooter>
          <Button size="lg" disabled={busy || short} aria-busy={busy} onClick={() => void move()}>
            {busy && <Loader2 className="animate-spin" />}
            {paysToday ? `Switch and pay ${formatMoney(paysToday)}` : when === "NOW" ? "Switch now" : `Switch on ${later}`}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function Line({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex justify-between gap-4">
      <dt className="text-muted-foreground min-w-0 break-words">{label}</dt>
      <dd>{value}</dd>
    </div>
  );
}
