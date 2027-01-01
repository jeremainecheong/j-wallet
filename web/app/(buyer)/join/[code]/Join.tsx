"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { useOnce } from "@/components/buyer/useOnce";
import { SignInCard } from "@/components/buyer/SignInCard";
import { ArrowRight, Check, Loader2, RefreshCw } from "@/components/icons";
import { Notice } from "@/components/subscriptions/Notice";
import { Pass } from "@/components/subscriptions/Pass";
import { PayWith, type Choice, type PayWithHandle } from "@/components/subscriptions/PayWith";
import { useCardPayment } from "@/components/subscriptions/useCardPayment";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { PaymentAttempt } from "@/graphql/checkout";
import {
  START_SUBSCRIPTION_MUTATION,
  SUBSCRIPTION_OFFER_QUERY,
  type Offer,
  type StartSubscriptionInput,
  type Subscription,
  type SubscriptionAnswer,
  type SubscriptionBuyer,
  type SubscriptionOfferData,
} from "@/graphql/subscriptions";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { offerText, standing } from "@/lib/subscriptions";
import { attemptSucceeded, declineMessage } from "../../checkout/[orderId]/checkoutState";
import { PAID_TICK } from "../../checkout/[orderId]/parts";
import { MoveError } from "../../wallet/parts";
import { useIdempotencyKey } from "../../wallet/useIdempotencyKey";

type Mine = { offer: Offer; viewer: SubscriptionBuyer | null };
type Paying = { subscription: Subscription; attempt: PaymentAttempt; fresh?: string };

// The pass beside what is asked about it.
const BESIDE = "grid items-start gap-x-16 gap-y-8 lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]";

// A shop's plan at its own address: what it is, what it costs and when, then one button. The server gives the offer as
// anyone sees it; what it means for this buyer (free days left, already joined) comes with the first read.
export function Join({ offer: seen }: { offer: Offer }) {
  const [mine, setMine] = useState<Mine | null>(null);
  const [failed, setFailed] = useState<string | null>(null);
  const [version, setVersion] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [paying, setPaying] = useState<Paying | null>(null);
  const [joined, setJoined] = useState<Subscription | null>(null);
  const how = useRef<PayWithHandle>(null);
  const [ready, setReady] = useState(false);
  const once = useOnce();
  const keys = useIdempotencyKey();
  const { code, price } = seen.plan;
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<SubscriptionOfferData, { code: string; currency: string }>(SUBSCRIPTION_OFFER_QUERY, { code, currency: price.currency }, { signal: controller.signal })
      .then(({ subscriptionOffer, viewer }) => {
        setFailed(null);
        setMine({ offer: subscriptionOffer ?? { ...seen, joinable: false }, viewer });
      })
      .catch((reason: unknown) => {
        if (!controller.signal.aborted) setFailed(reason instanceof Error ? reason.message : "Something went wrong.");
      });
    return () => controller.abort();
    // seen never changes on this page.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [code, price.currency, version]);

  // The refused card is gone before the form is back, or the form would offer it again.
  async function refused(attempt: PaymentAttempt, card?: string) {
    if (card) await import("@/components/buyer/PaymentMethodPicker").then((m) => m.discardCard(card)).catch(() => {});
    setPaying(null);
    setError(declineMessage(attempt));
    reload();
  }

  useCardPayment(paying?.attempt ?? null, seen.merchantName, (attempt) => {
    if (!paying) return;
    if (!attemptSucceeded(attempt)) return void refused(attempt, paying.fresh);
    setPaying(null);
    setJoined({ ...paying.subscription, status: "ACTIVE" });
  });

  async function join(offer: Offer) {
    setBusy(true);
    setError(null);
    let choice: Choice | { error: string } | undefined;
    try {
      choice = await how.current?.choice();
    } catch (reason) {
      choice = { error: reason instanceof Error ? reason.message : "Could not use this card." };
    }
    if (!choice || "error" in choice) {
      setError(choice?.error ?? "That is not ready yet. Try again.");
      return setBusy(false);
    }
    const { fresh, ...terms } = choice;
    const input = { planId: offer.plan.id, dueTodayMinor: offer.dueToday.amountMinor, ...terms };
    try {
      const { startSubscription: answer } = await graphql<{ startSubscription: SubscriptionAnswer }, { input: StartSubscriptionInput }>(
        START_SUBSCRIPTION_MUTATION,
        { input: { ...input, idempotencyKey: keys.keyFor(JSON.stringify(input)) } },
      );
      const [refusal] = answer.errors;
      keys.answered(refusal?.code);
      if (answer.subscription && answer.paymentAttempt) {
        setPaying({ subscription: answer.subscription, attempt: answer.paymentAttempt, fresh: fresh && terms.savedPaymentMethodId });
      } else if (answer.subscription) setJoined(answer.subscription);
      else {
        setError(refusal?.message ?? "That did not go through.");
        if (refusal?.code === "OFFER_CHANGED" || refusal?.code === "ALREADY_JOINED") reload();
      }
    } catch (reason) {
      setError(keys.unanswered(reason));
    } finally {
      setBusy(false);
    }
  }

  if (joined) return <Joined subscription={joined} />;
  const offer = mine?.offer ?? seen;
  return (
    <div className={BESIDE}>
      <Pass shop={offer.merchantName} plan={offer.plan} trial={offer.trial} photo />
      {failed ? (
        <div role="alert" className="space-y-5">
          <p className="text-muted-foreground text-lg">{failed}</p>
          <Button variant="outline" size="lg" onClick={reload}>
            <RefreshCw /> Try again
          </Button>
        </div>
      ) : !mine ? (
        <Skeleton className="h-80 rounded-[1.75rem]" aria-label="Loading" />
      ) : paying ? (
        <Waiting />
      ) : offer.subscriptionId ? (
        <Notice title="You already have this" body="See when it renews, change how you pay, or end it.">
          <Button asChild size="xl">
            <Link href={`/subscriptions/${offer.subscriptionId}`}>Open it</Link>
          </Button>
        </Notice>
      ) : !offer.joinable ? (
        <Notice title="Not taking new members" body={`${offer.merchantName} is not letting anyone else join at the moment.`}>
          <Button asChild size="xl" variant="outline">
            <Link href="/wallet">Go to your wallet</Link>
          </Button>
        </Notice>
      ) : !mine.viewer ? (
        <SignInCard plain title="Sign in to join" guest={false} onSignedIn={reload} />
      ) : (
        <form
          className="space-y-6"
          onSubmit={(event) => {
            event.preventDefault();
            once(() => join(offer));
          }}
        >
          <PayWith key={version} ref={how} viewer={mine.viewer} due={offer.dueToday} disabled={busy} onReady={setReady} />
          <MoveError message={error} />
          <Button type="submit" size="xl" className="w-full" disabled={busy || !ready} aria-busy={busy}>
            {busy && <Loader2 className="animate-spin" />}
            {isZero(offer.dueToday) ? "Start for free" : `Join and pay ${formatMoney(offer.dueToday)}`}
          </Button>
          <p className="text-pretty">
            <span data-testid="offer-terms">{offerText(offer, new Date())}</span> That takes one step in your wallet, at any time.
            {mine.viewer.email && ` ${offer.merchantName} will see your email address.`}
          </p>
        </form>
      )}
    </div>
  );
}

function Waiting() {
  return (
    <div className="py-4" role="status">
      <Loader2 className="mb-5 size-9 animate-spin" aria-hidden />
      <h2 className="font-display text-[2rem] leading-[1.06]">Paying with your card</h2>
      <p className="text-muted-foreground mt-3 max-w-sm text-lg text-pretty">This takes a few seconds. Your bank may ask you to confirm.</p>
    </div>
  );
}

// What was joined, as the pass it is from now on.
function Joined({ subscription }: { subscription: Subscription }) {
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    window.scrollTo({ top: 0 });
    heading.current?.focus({ preventScroll: true });
  }, []);
  const { merchantName: shop, plan } = subscription;
  return (
    <div className={BESIDE}>
      <div className="lg:pt-6">
        <span aria-hidden className={PAID_TICK}>
          <Check />
        </span>
        <h1 ref={heading} tabIndex={-1} className="font-display rise-in mt-5 text-[2.9rem] leading-[1.04] text-balance outline-none md:text-[3.75rem]">
          You are in.
        </h1>
        <p className="rise-in text-muted-foreground mt-3 text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
          {plan.name} at {shop}. {standing(subscription, new Date())}
        </p>
        <div className="mt-8 grid gap-2">
          <Button asChild size="xl">
            <Link href={`/subscriptions/${subscription.id}`}>
              See your subscription <ArrowRight />
            </Link>
          </Button>
          <Button asChild size="xl" variant="ghost">
            <Link href="/wallet">Back to your wallet</Link>
          </Button>
        </div>
      </div>
      <Pass heading="h2" shop={shop} plan={plan} left={subscription.usesLeft} />
    </div>
  );
}
