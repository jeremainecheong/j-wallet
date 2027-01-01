"use client";

import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { SignInCard } from "@/components/buyer/SignInCard";
import { ChevronLeft, Loader2, RefreshCw } from "@/components/icons";
import { Notice } from "@/components/subscriptions/Notice";
import { Pass } from "@/components/subscriptions/Pass";
import { useCardPayment } from "@/components/subscriptions/useCardPayment";
import { UsePass } from "@/components/subscriptions/UsePass";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { PaymentAttempt } from "@/graphql/checkout";
import {
  PAY_SUBSCRIPTION_MUTATION,
  STOP_SUBSCRIPTION_PAYMENT_MUTATION,
  SUBSCRIPTION_QUERY,
  type PaySubscriptionInput,
  type Subscription,
  type SubscriptionAnswer,
  type SubscriptionBuyer,
  type SubscriptionData,
  type SubscriptionDetails,
  type SubscriptionPayment,
  type SubscriptionUse,
} from "@/graphql/subscriptions";
import { useFreshOnReturn } from "@/lib/app/fresh";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { covers, formatMoney } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { dayText, mark, standing, tryingNow } from "@/lib/subscriptions";
import { attemptSucceeded, declineMessage } from "../../checkout/[orderId]/checkoutState";
import { MoveError } from "../../wallet/parts";
import { useIdempotencyKey } from "../../wallet/useIdempotencyKey";
import { CancelDialog, ChangePayment, KeepButton, PauseDialog } from "./changes";
import { SwitchDialog } from "./switch";

type State =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "missing" }
  | { kind: "failed"; message: string }
  | { kind: "ready"; details: SubscriptionDetails; viewer: SubscriptionBuyer };

// The pass beside everything that can be changed about it.
const BESIDE = "grid items-start gap-x-16 gap-y-9 lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]";

// One subscription, run by the person who pays for it: what happens next, and every way to change that.
export function SubscriptionPage({ id }: { id: string }) {
  const [state, setState] = useState<State>({ kind: "loading" });
  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);
  useFreshOnReturn(reload);

  useEffect(() => {
    const controller = new AbortController();
    graphql<SubscriptionData, { id: string; currency: string }>(SUBSCRIPTION_QUERY, { id, currency: "USD" }, { signal: controller.signal })
      .then(({ subscription, viewer }) => {
        if (!viewer) setState({ kind: "signedOut" });
        else setState(subscription ? { kind: "ready", details: subscription, viewer } : { kind: "missing" });
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED") return setState({ kind: "signedOut" });
        const message = error instanceof Error ? error.message : "Something went wrong.";
        // What is on the screen stays while a newer look fails.
        setState((now) => (now.kind === "ready" ? now : { kind: "failed", message }));
      });
    return () => controller.abort();
  }, [id, version]);

  // The page follows a try that is about to be made, so it does not keep saying the old thing.
  useEffect(() => {
    if (state.kind !== "ready" || !tryingNow(state.details.subscription, new Date())) return;
    const timer = setTimeout(reload, 5000);
    return () => clearTimeout(timer);
  }, [state, reload]);

  switch (state.kind) {
    case "loading":
      return (
        <div className={BESIDE} aria-busy="true" aria-label="Loading subscription">
          <Skeleton className="h-[30rem] rounded-[1.75rem]" />
          <Skeleton className="h-72 rounded-[1.75rem]" />
        </div>
      );
    case "signedOut":
      return (
        <div className="mx-auto max-w-md pt-4 md:pt-10">
          <h1 className="sr-only">Your subscription</h1>
          <SignInCard plain title="Sign in to see it" guest={false} onSignedIn={reload} />
        </div>
      );
    case "missing":
      return (
        <Notice heading="h1" title="No such subscription" body="It may belong to another address of yours. Sign in with that one to see it.">
          <Button asChild size="lg">
            <Link href="/wallet">Open your wallet</Link>
          </Button>
        </Notice>
      );
    case "failed":
      return (
        <Notice heading="h1" title="Could not load this" body={state.message}>
          <Button size="lg" onClick={reload}>
            <RefreshCw /> Try again
          </Button>
        </Notice>
      );
  }
  const { details, viewer } = state;
  return (
    <Details
      details={details}
      viewer={viewer}
      onReload={reload}
      onChange={(subscription) => {
        setState({ ...state, details: { ...details, subscription } });
        reload();
      }}
    />
  );
}

function Details({
  details,
  viewer,
  onChange,
  onReload,
}: {
  details: SubscriptionDetails;
  viewer: SubscriptionBuyer;
  onChange: (subscription: Subscription) => void;
  onReload: () => void;
}) {
  const { subscription: sub, payments, uses, switches, paymentAttempt } = details;
  // The payment started here, or the one jwallet says is under way, until it has ended.
  const [started, setStarted] = useState<PaymentAttempt | null>(null);
  const [ended, setEnded] = useState<string | null>(null);
  const attempt = [started, paymentAttempt].find((one) => one && one.id !== ended) ?? null;
  const [error, setError] = useState<string | null>(null);
  const over = sub.status === "CANCELED";
  const waiting = sub.status === "TRIALING" || sub.status === "ACTIVE";
  // Only what is on the page now can be paid by hand; a renewal under way is left to finish.
  const owed = sub.status === "PAST_DUE" || (sub.status === "PAUSED" && sub.stoppedBy !== "SHOP");
  return (
    <div className="space-y-4">
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/wallet">
          <ChevronLeft /> Wallet
        </Link>
      </Button>
      <div className={BESIDE}>
      <Pass shop={sub.merchantName} plan={sub.plan} badge={mark(sub)} left={sub.usesLeft}>
        <p className="text-lg font-medium text-pretty" data-testid="subscription-standing">
          {standing(sub, new Date())}
        </p>
        <UsePass sub={sub} uses={uses} onUsed={onChange} />
      </Pass>
      <div className="space-y-8">
      {error && <MoveError message={error} />}
      {attempt ? (
        <UnderWay
          sub={sub}
          attempt={attempt}
          onEnded={(last) => {
            setEnded(last.id);
            if (attemptSucceeded(last)) toast.success(`Paid ${formatMoney(last.amount)} to ${sub.merchantName}`);
            else setError(declineMessage(last).replace(" or your wallet", ""));
            onReload();
          }}
        />
      ) : owed ? (
        <PayNow
          sub={sub}
          viewer={viewer}
          onError={setError}
          onPaid={(answer) => {
            if (answer.paymentAttempt) setStarted(answer.paymentAttempt);
            else {
              toast.success(`Paid ${formatMoney(sub.plan.price)} to ${sub.merchantName}`);
              onChange(answer.subscription!);
            }
          }}
        />
      ) : null}
      {!over && <ChangePayment sub={sub} viewer={viewer} disabled={attempt !== null} onChange={onChange} />}
      {over ? (
        <Button asChild size="xl" className="w-full">
          <Link href={`/join/${sub.plan.code}`}>Join again</Link>
        </Button>
      ) : (
        <div className="grid gap-2.5">
          {waiting && (sub.ends || sub.pauses) && sub.stoppedBy === "BUYER" && <KeepButton sub={sub} onChange={onChange} />}
          {waiting && sub.nextPlan && !sub.ends && !sub.pauses && <KeepButton sub={sub} onChange={onChange} />}
          {!sub.nextPlan && (
            <SwitchDialog
              sub={sub}
              switches={switches}
              viewer={viewer}
              disabled={attempt !== null}
              onStale={onReload}
              onSwitched={(answer) => {
                setError(null);
                if (answer.paymentAttempt) setStarted(answer.paymentAttempt);
                else onChange(answer.subscription!);
              }}
            />
          )}
          {waiting && !sub.ends && !sub.pauses && <PauseDialog sub={sub} disabled={attempt !== null} onChange={onChange} />}
          {!sub.ends && sub.status !== "JOINING" && <CancelDialog sub={sub} onChange={onChange} />}
        </div>
      )}
      {uses.length > 0 && <Uses uses={uses} />}
      {payments.length > 0 && <Payments payments={payments} />}
      </div>
      </div>
    </div>
  );
}

// What is overdue, or the first period after a pause.
function PayNow({
  sub,
  viewer,
  onPaid,
  onError,
}: {
  sub: Subscription;
  viewer: SubscriptionBuyer;
  onPaid: (answer: SubscriptionAnswer) => void;
  onError: (message: string | null) => void;
}) {
  const [busy, setBusy] = useState(false);
  const keys = useIdempotencyKey();
  const { price } = sub.plan;
  const short = sub.payWith === "WALLET" && !sub.cardId && !covers(viewer.wallet.available, price);

  async function pay() {
    setBusy(true);
    onError(null);
    try {
      const input = { id: sub.id, amountMinor: price.amountMinor };
      const { paySubscription: answer } = await graphql<{ paySubscription: SubscriptionAnswer }, { input: PaySubscriptionInput }>(PAY_SUBSCRIPTION_MUTATION, {
        input: { ...input, idempotencyKey: keys.keyFor(JSON.stringify(input)) },
      });
      const [refusal] = answer.errors;
      keys.answered(refusal?.code);
      if (answer.subscription) onPaid(answer);
      else onError(refusal?.message ?? "That did not go through.");
    } catch (reason) {
      onError(keys.unanswered(reason));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="grid gap-2">
      <Button size="xl" disabled={busy || short} aria-busy={busy} onClick={() => void pay()}>
        {busy && <Loader2 className="animate-spin" />}
        {sub.status === "PAUSED" ? "Start again for" : "Pay"} {formatMoney(price)}
      </Button>
      {short && (
        <p className="text-muted-foreground">
          Your balance is {formatMoney(viewer.wallet.available)}.{" "}
          <Link href="/wallet" className="text-foreground font-medium underline underline-offset-4">
            Top up
          </Link>{" "}
          or pay with a card.
        </p>
      )}
    </div>
  );
}

// A card payment that has not ended. When the bank asks, the buyer can answer or give up and use something else.
function UnderWay({ sub, attempt, onEnded }: { sub: Subscription; attempt: PaymentAttempt; onEnded: (attempt: PaymentAttempt) => void }) {
  const { asking, unanswered } = useCardPayment(attempt, sub.merchantName, onEnded);
  const [stopping, setStopping] = useState(false);

  async function stop() {
    setStopping(true);
    try {
      const variables = { input: { id: sub.id } };
      const { stopSubscriptionPayment } = await graphql<{ stopSubscriptionPayment: SubscriptionAnswer }, typeof variables>(STOP_SUBSCRIPTION_PAYMENT_MUTATION, variables);
      const [refusal] = stopSubscriptionPayment.errors;
      if (!refusal) return; // The payment ends in a moment, and the page follows it.
      toast.error(refusal.message);
    } catch (reason) {
      toast.error(reason instanceof Error ? reason.message : "Something went wrong.");
    }
    setStopping(false);
  }

  return (
    <div className="bg-vault rounded-[1.75rem] p-6 md:p-8" role="status">
      <Loader2 className="mb-4 size-8 animate-spin" aria-hidden />
      <h2 className="font-display text-2xl">{asking ? "Confirm with your bank" : "Paying with your card"}</h2>
      <p className="text-muted-foreground mt-2 text-pretty">
        {unanswered ? "Your bank needs to confirm this. Reload this page to see its question again." : asking ? "Your bank wants to know it is you." : "This takes a few seconds."}
      </p>
      {asking && (
        <Button variant="outline" size="lg" className="mt-5" disabled={stopping} onClick={() => void stop()}>
          {stopping && <Loader2 className="animate-spin" />}
          Do not pay with this card
        </Button>
      )}
    </div>
  );
}

function Part({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section>
      <h2 className="font-display mb-3 text-[1.5rem] leading-[1.02]">{title}</h2>
      {children}
    </section>
  );
}

function Uses({ uses }: { uses: SubscriptionUse[] }) {
  const now = new Date();
  const time = (at: string) => new Date(at).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });
  return (
    <Part title="Used">
      <ul className="divide-y border-y" data-testid="subscription-uses">
        {uses.slice(0, 7).map((use) => (
          <li key={use.id} className="flex min-h-14 items-center justify-between gap-4 py-3">
            <span className={use.undone ? "text-muted-foreground" : "font-medium"}>
              {dayText(use.usedAt, now)}, {time(use.usedAt)}
            </span>
            <span className="text-muted-foreground tabular">{use.undone ? "Given back" : use.number}</span>
          </li>
        ))}
      </ul>
    </Part>
  );
}

function Payments({ payments }: { payments: SubscriptionPayment[] }) {
  const now = new Date();
  // The plan is named once there has been more than one.
  const several = new Set(payments.map(({ planName }) => planName)).size > 1;
  return (
    <Part title="Payments">
      <ul className="divide-y border-y" data-testid="subscription-payments">
        {payments.map((payment) => (
          <li key={payment.id} className="flex min-h-18 items-center justify-between gap-4 py-3">
            <span>
              <span className="block font-medium">{payment.paid ? dayText(payment.at, now) : "Not paid yet"}</span>
              <span className="text-muted-foreground">
                {several && payment.planName ? `${payment.planName}, ` : "For "}
                {dayText(payment.periodStart, now)} to {dayText(payment.periodEnd, now)}
              </span>
            </span>
            <span className="tabular shrink-0 text-right">
              <span className={payment.paid ? "block font-semibold" : "text-muted-foreground block"}>{formatMoney(payment.amount)}</span>
              {!isZero(payment.credit) && <span className="text-muted-foreground">after {formatMoney(payment.credit)} off</span>}
            </span>
          </li>
        ))}
      </ul>
    </Part>
  );
}
