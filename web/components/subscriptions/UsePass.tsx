"use client";

import { useEffect, useRef, useState } from "react";
import { MoveError } from "@/app/(buyer)/wallet/parts";
import { useIdempotencyKey } from "@/app/(buyer)/wallet/useIdempotencyKey";
import { Coin } from "@/components/brand/Coin";
import { Check, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import { USE_SUBSCRIPTION_MUTATION, type Subscription, type SubscriptionUse, type UseSubscriptionAnswer, type UseSubscriptionInput } from "@/graphql/subscriptions";
import { graphql } from "@/lib/graphql";
import { counted, leftText, nextOne } from "@/lib/includes";
import { includesOf, moreText, periodOf } from "@/lib/subscriptions";
import { cn } from "@/lib/utils";

// How long somebody may still be standing at the counter with the one they used.
const STILL_THERE_MS = 10 * 60_000;

// What the plan includes, had at the counter: one button, then a live screen to hold up. The shop's till shows the same
// number at the same moment, so a picture of this screen is worth nothing.
export function UsePass({ sub, uses, onUsed }: { sub: Subscription; uses: SubscriptionUse[]; onUsed: (subscription: Subscription) => void }) {
  const includes = includesOf(sub.plan);
  const [open, setOpen] = useState(false);
  const [use, setUse] = useState<SubscriptionUse | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const keys = useIdempotencyKey();
  const now = new Date();
  if (!includes || !(sub.status === "ACTIVE" || sub.status === "TRIALING")) return null;
  const last = uses.find((one) => !one.undone);
  const recent = last && now.getTime() - new Date(last.usedAt).getTime() < STILL_THERE_MS ? last : null;
  const name = nextOne(includes);

  function show(one: SubscriptionUse | null) {
    setUse(one);
    setError(null);
    setOpen(true);
  }

  async function take() {
    setBusy(true);
    setError(null);
    try {
      const { useSubscription: answer } = await graphql<{ useSubscription: UseSubscriptionAnswer }, { input: UseSubscriptionInput }>(USE_SUBSCRIPTION_MUTATION, {
        input: { id: sub.id, idempotencyKey: keys.keyFor(sub.id) },
      });
      const [refusal] = answer.errors;
      keys.answered(refusal?.code);
      if (answer.use && answer.subscription) {
        setUse(answer.use);
        onUsed(answer.subscription);
      } else setError(refusal?.message ?? "That did not go through.");
    } catch (reason) {
      setError(keys.unanswered(reason));
    } finally {
      setBusy(false);
    }
  }

  return (
    <section aria-label="Use it" className="surface space-y-4 p-6 text-center">
      <div>
        <h2 className="font-display text-2xl text-balance" data-testid="uses-left">
          {sub.usesLeft === 0 && name.startsWith("today") ? `You had ${name}` : leftText(sub.usesLeft, includes, periodOf(sub.plan))}
        </h2>
        <p className="text-muted-foreground mt-1 text-sm text-pretty">{sub.usesLeft > 0 ? "Use it when you are at the counter." : moreText(sub, now)}</p>
      </div>
      {sub.usesLeft > 0 && (
        <Button size="xl" className="w-full" onClick={() => show(null)}>
          Use {name}
        </Button>
      )}
      {recent && (
        <Button variant="outline" size="lg" className="w-full" onClick={() => show(recent)}>
          Show the one you just used
        </Button>
      )}
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className={cn(use && "bg-vault ring-foil text-vault-foreground max-sm:h-dvh max-sm:max-h-none max-sm:rounded-none sm:max-w-sm")}>
          {use ? (
            <Live shop={sub.merchantName} plan={sub.plan.name} what={counted(1, includes.name)} use={use} onDone={() => setOpen(false)} />
          ) : (
            <div className="grid gap-5 text-center">
              <div className="space-y-2 pt-2">
                <DialogTitle className="font-display text-2xl">Are you at the counter?</DialogTitle>
                <DialogDescription className="text-pretty">{sub.merchantName} sees it the moment you press, and it counts as used.</DialogDescription>
              </div>
              {error && <MoveError message={error} />}
              <Button size="xl" disabled={busy} aria-busy={busy} onClick={() => void take()}>
                {busy && <Loader2 className="animate-spin" />}
                Use {name}
              </Button>
              <Button variant="ghost" size="lg" disabled={busy} onClick={() => setOpen(false)}>
                Not yet
              </Button>
            </div>
          )}
        </DialogContent>
      </Dialog>
    </section>
  );
}

const time = (at: Date) => at.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", second: "2-digit" });

// The clock runs and the light moves, which a picture cannot do.
function Live({ shop, plan, what, use, onDone }: { shop: string; plan: string; what: string; use: SubscriptionUse; onDone: () => void }) {
  const [now, setNow] = useState(() => new Date());
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => title.current?.focus({ preventScroll: true }), []);
  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(timer);
  }, []);
  const minutes = Math.floor((now.getTime() - new Date(use.usedAt).getTime()) / 60_000);
  return (
    <div className="flex min-h-0 flex-col items-center justify-center gap-7 text-center max-sm:h-full" data-testid="live-pass">
      <div className="relative">
        <span className="border-gold/60 absolute -inset-3 animate-ping rounded-full border-2 [animation-duration:2s] motion-reduce:animate-none" aria-hidden />
        <Coin name={shop} className="size-24 text-4xl ring-2 ring-white/40" />
        <span className="pop-in bg-gold text-gold-foreground absolute -right-2 -bottom-2 grid size-10 place-items-center rounded-full">
          <Check className="size-5" aria-hidden />
        </span>
      </div>
      <div className="space-y-2">
        <DialogTitle ref={title} tabIndex={-1} className="font-display text-5xl leading-[1.05] text-balance outline-none">
          {what}
        </DialogTitle>
        <DialogDescription className="text-vault-muted text-base">
          {plan} at {shop}
        </DialogDescription>
      </div>
      <p className="tabular text-2xl font-medium" data-testid="live-clock">
        {time(now)}
      </p>
      <div className="w-full border-t border-white/12 pt-6">
        <p className="text-vault-muted text-sm">The till shows this number too</p>
        <p className="tabular big-text:text-[14vw] mt-1 text-6xl font-semibold tracking-[0.12em] [text-indent:0.12em]" data-testid="use-number">
          {use.number}
        </p>
        <p className="text-vault-muted mt-3 text-sm">{minutes < 1 ? "Used just now" : `Used ${minutes} ${minutes === 1 ? "minute" : "minutes"} ago`}</p>
      </div>
      <Button size="lg" className="bg-white/14 text-vault-foreground w-full hover:bg-white/20" onClick={onDone}>
        Done
      </Button>
    </div>
  );
}
