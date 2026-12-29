"use client";

import { useRef, useState } from "react";
import { useOnce } from "@/components/buyer/useOnce";
import { toast } from "sonner";
import { useSavedCards } from "@/app/(buyer)/wallet/useSavedCards";
import { brandName } from "@/components/buyer/CardBrand";
import { CreditCard, Loader2, Wallet } from "@/components/icons";
import { PayWith, type PayWithHandle } from "@/components/subscriptions/PayWith";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import {
  CHANGE_SUBSCRIPTION_MUTATION,
  SET_SUBSCRIPTION_PAYMENT_MUTATION,
  type ChangeSubscriptionInput,
  type SetSubscriptionPaymentInput,
  type Subscription,
  type SubscriptionAnswer,
  type SubscriptionBuyer,
} from "@/graphql/subscriptions";
import { graphql } from "@/lib/graphql";
import { dayText, planPrice } from "@/lib/subscriptions";
import { cn } from "@/lib/utils";
import { MoveError } from "../../wallet/parts";

type Changed = { sub: Subscription; onChange: (subscription: Subscription) => void };

// Repeating a change does nothing more, so after a lost answer pressing again is safe.
function useChange(onChange: (subscription: Subscription) => void) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function change(input: ChangeSubscriptionInput, done: string): Promise<boolean> {
    setBusy(true);
    setError(null);
    try {
      const { changeSubscription: answer } = await graphql<{ changeSubscription: SubscriptionAnswer }, { input: ChangeSubscriptionInput }>(CHANGE_SUBSCRIPTION_MUTATION, { input });
      if (!answer.subscription) {
        setError(answer.errors[0]?.message ?? "That did not go through.");
        return false;
      }
      toast.success(done);
      onChange(answer.subscription);
      return true;
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Something went wrong.");
      return false;
    } finally {
      setBusy(false);
    }
  }
  return { busy, error, change };
}

export function KeepButton({ sub, onChange }: Changed) {
  const { busy, error, change } = useChange(onChange);
  return (
    <>
      <Button size="xl" disabled={busy} onClick={() => void change({ id: sub.id, change: "KEEP" }, "It carries on as before")}>
        {busy && <Loader2 className="animate-spin" />}
        {sub.ends ? "Keep it after all" : sub.pauses ? "Do not pause" : `Stay on ${sub.plan.name}`}
      </Button>
      <MoveError message={error} />
    </>
  );
}

// One step, as easy as joining was, and it says exactly what happens.
export function CancelDialog({ sub, onChange }: Changed) {
  const [open, setOpen] = useState(false);
  const { busy, error, change } = useChange(onChange);
  const atOnce = sub.status === "PAST_DUE" || sub.status === "PAUSED";
  const until = dayText(sub.periodEnd, new Date());
  const what = atOnce
    ? `It ends now. ${sub.status === "PAST_DUE" ? "You do not have to pay what is overdue." : "Nothing more is charged."}`
    : sub.status === "TRIALING"
      ? `You keep it until your free days end on ${until}, and you are not charged.`
      : `You keep it until ${until}, which is paid for. Nothing more is charged after that.`;
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
      <DialogTrigger asChild>
        <Button variant="ghost" size="lg" className="text-destructive hover:text-destructive">
          End subscription
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>End {sub.plan.name}?</DialogTitle>
          <DialogDescription>{what}</DialogDescription>
        </DialogHeader>
        <MoveError message={error} />
        <DialogFooter>
          <Button variant="outline" disabled={busy} onClick={() => setOpen(false)}>
            Keep it
          </Button>
          <Button
            variant="destructive"
            disabled={busy}
            onClick={() => void change({ id: sub.id, change: "CANCEL" }, atOnce ? "Ended" : `Ends on ${until}`).then((ok) => ok && setOpen(false))}
          >
            {busy && <Loader2 className="animate-spin" />}
            End it
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

const PAUSES = [
  { months: 1, label: "1 month" },
  { months: 2, label: "2 months" },
  { months: 3, label: "3 months" },
  { months: 0, label: "Until I start it again" },
];

export function PauseDialog({ sub, disabled, onChange }: Changed & { disabled: boolean }) {
  const [open, setOpen] = useState(false);
  const [months, setMonths] = useState(1);
  const { busy, error, change } = useChange(onChange);
  const now = new Date();
  const until = dayText(sub.periodEnd, now);
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
      <DialogTrigger asChild>
        <Button variant="outline" size="lg" disabled={disabled}>
          Pause
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Take a break?</DialogTitle>
          <DialogDescription>
            You keep it until {until}. Then nothing is charged {months === 0 ? "until you start it again" : `for ${months === 1 ? "a month" : `${months} months`}, and it starts again for ${planPrice(sub.nextPlan ?? sub.plan)}`}.
          </DialogDescription>
        </DialogHeader>
        <fieldset className="grid gap-2" disabled={busy}>
          <legend className="sr-only">For how long</legend>
          {PAUSES.map((choice) => (
            <label
              key={choice.months}
              className={cn(
                "has-focus-visible:ring-ring/50 flex min-h-12 cursor-pointer items-center rounded-2xl border px-4 text-sm font-medium has-focus-visible:ring-[3px]",
                months === choice.months ? "border-primary bg-primary/5" : "hover:bg-muted/60",
              )}
            >
              <input type="radio" name="months" className="sr-only" checked={months === choice.months} onChange={() => setMonths(choice.months)} />
              {choice.label}
            </label>
          ))}
        </fieldset>
        <MoveError message={error} />
        <DialogFooter>
          <Button disabled={busy} onClick={() => void change({ id: sub.id, change: "PAUSE", months }, `Pauses on ${until}`).then((ok) => ok && setOpen(false))}>
            {busy && <Loader2 className="animate-spin" />}
            Pause from {until}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// What pays, and the way to change it.
export function ChangePayment({ sub, viewer, disabled, onChange }: Changed & { viewer: SubscriptionBuyer; disabled: boolean }) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const how = useRef<PayWithHandle>(null);
  const [ready, setReady] = useState(false);
  const once = useOnce();
  const { cards, add } = useSavedCards(viewer.email !== null);
  const card = cards?.find(({ id }) => id === sub.cardId);
  const cardName = card ? `${brandName(card.brand)} ending ${card.last4}` : "a card that is no longer saved";
  const wallet = sub.payWith === "WALLET";
  const Icon = wallet ? Wallet : CreditCard;

  async function save() {
    setBusy(true);
    setError(null);
    try {
      const choice = await how.current?.choice();
      if (!choice || "error" in choice) return setError(choice?.error ?? "That is not ready yet. Try again.");
      const input = { id: sub.id, payWith: choice.payWith, savedPaymentMethodId: choice.savedPaymentMethodId };
      const { setSubscriptionPayment: answer } = await graphql<{ setSubscriptionPayment: SubscriptionAnswer }, { input: SetSubscriptionPaymentInput }>(
        SET_SUBSCRIPTION_PAYMENT_MUTATION,
        { input },
      );
      if (!answer.subscription) return setError(answer.errors[0]?.message ?? "That did not go through.");
      setOpen(false);
      if (choice.fresh) {
        const { SAVED_CARDS_QUERY } = await import("@/graphql/cards");
        const { viewer: mine } = await graphql<import("@/graphql/cards").SavedCardsData>(SAVED_CARDS_QUERY);
        mine?.paymentMethods.forEach(add);
      }
      toast.success(sub.status === "PAST_DUE" ? "Saved. We are trying the payment again" : "Saved");
      onChange(answer.subscription);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Something went wrong.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="surface flex min-h-16 items-center gap-3 py-3 pr-3 pl-4">
      <Icon className="size-5 shrink-0" aria-hidden />
      <p className="min-w-0 flex-1 text-sm" data-testid="pays-with">
        <span className="block font-medium">{wallet ? "jwallet balance" : cards === null ? "Card" : `Your ${cardName}`.replace("Your a ", "A ")}</span>
        <span className="text-muted-foreground">{wallet && sub.cardId ? `Then ${cardName}, if it is too low` : "Pays each time"}</span>
      </p>
      <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
        <DialogTrigger asChild>
          <Button variant="outline" size="sm" disabled={disabled} aria-label="Change how you pay">
            Change
          </Button>
        </DialogTrigger>
        <DialogContent className="sm:max-w-md">
          <form
            className="grid grid-cols-1 gap-5"
            onSubmit={(event) => {
              event.preventDefault();
              once(save);
            }}
          >
            <DialogHeader>
              <DialogTitle>How do you want to pay?</DialogTitle>
              <DialogDescription>
                {sub.status === "PAST_DUE" ? "The overdue payment is tried again as soon as you save." : `Used from the next payment on. Nothing is charged now.`}
              </DialogDescription>
            </DialogHeader>
            <PayWith ref={how} viewer={viewer} due={{ ...sub.plan.price, amountMinor: "0" }} disabled={busy} current={sub} onReady={setReady} />
            <MoveError message={error} />
            <DialogFooter>
              <Button type="submit" size="lg" disabled={busy || !ready}>
                {busy && <Loader2 className="animate-spin" />}
                Save
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
}
