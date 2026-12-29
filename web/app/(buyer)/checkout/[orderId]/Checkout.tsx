"use client";

import Link from "next/link";
import { ArtIcon, type ArtIconName } from "@/components/art-icons";
import { AlertCircle, ArrowRight, Award, CreditCard, Layers, Loader2, RotateCcw, ShieldCheck, Wallet } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import { returnLink } from "@/lib/returnUrl";
import { cn } from "@/lib/utils";
import dynamic from "next/dynamic";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import {
  APPROVE_ORDER_MUTATION,
  CHECKOUT_QUERY,
  ORDER_PREVIEW_QUERY,
  PAYMENT_ATTEMPT_QUERY,
  type ApproveOrderData,
  type ApproveOrderVariables,
  type CheckoutData,
  type FundingOption,
  type FundingPlan,
  type Order,
  type OrderPreviewData,
  type PaymentAttempt,
  type PaymentAttemptData,
} from "@/graphql/checkout";
import {
  attemptKey,
  clearAttemptKey,
  markSignedOut,
  forgetAttempt,
  rememberAttempt,
  rememberedAttempt,
} from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { covers, formatMoney } from "@/lib/money";
import { afterReward, isZero, offerText } from "@/lib/rewards";
import { CheckoutReward, RewardOutcomePanel } from "@/components/rewards/CheckoutReward";
import type { OrderReward, RewardOutcome } from "@/graphql/rewards";
import { SignInCard } from "@/components/buyer/SignInCard";
import { PocketFront } from "@/components/buyer/Pocket";
import { MerchantAvatar } from "@/components/buyer/MerchantAvatar";
import type { PaymentMethodPickerHandle } from "@/components/buyer/PaymentMethodPicker";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { Coin } from "@/components/brand/Coin";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { attemptEnded, attemptSucceeded, checkoutReducer, offered, payable } from "./checkoutState";

// Card entry and Stripe load only for a buyer who pays by card.
const cardForm = () => import("@/components/buyer/PaymentMethodPicker");
const PaymentMethodPicker = dynamic(() => cardForm().then((m) => m.PaymentMethodPicker), {
  ssr: false,
  loading: () => <Skeleton className="h-24 rounded-xl" />,
});

// Buyer surfaces sit on space, not borders (DESIGN.md).
const SURFACE = "surface border-0";

function orderRef(order: Order) {
  return order.merchantReference || `#${order.id.slice(0, 8)}`;
}

// "Order #1048", without doubling the word when the merchant's reference already starts with it.
function orderLine(order: Order) {
  const ref = orderRef(order);
  return /^order\b/i.test(ref) ? ref : `Order ${ref}`;
}

const STATUS_LABEL = { CREATED: "Awaiting payment", APPROVED: "Processing", COMPLETED: "Paid", VOIDED: "Cancelled" } as const;
const POLL_MS = 1500;
const SLOW_POLL_MS = 5000;
const SLOW_AFTER_MS = 30_000;

async function loadAttempt(id: string, signal?: AbortSignal): Promise<PaymentAttempt | null> {
  const data = await graphql<PaymentAttemptData, { id: string }>(PAYMENT_ATTEMPT_QUERY, { id }, { signal });
  return data.paymentAttempt;
}

export function Checkout({ orderId }: { orderId: string }) {
  const [state, dispatch] = useReducer(checkoutReducer, { kind: "loading" });
  const card = useRef<PaymentMethodPickerHandle>(null);
  const [actionNote, setActionNote] = useState<string | null>(null);
  // The card used by the attempt in flight, so a failure can reselect it, or
  // drop it again when this attempt is what saved it.
  const lastCard = useRef<{ id: string; fresh: boolean } | null>(null);
  // Mutation results may leave the merchant out; keep the name from the first read.
  const [payee, setPayee] = useState<string | null>(null);
  // What the shop gives back, whether to use it now, and what the payment earned.
  const [offer, setOffer] = useState<OrderReward | null>(null);
  const [useIt, setUseIt] = useState(true);
  const [outcome, setOutcome] = useState<RewardOutcome | null>(null);
  const payeeName = useRef<string | null>(null);
  useEffect(() => {
    payeeName.current = payee;
  }, [payee]);
  const [cardPrefs, setCardPrefs] = useState<{ prefer?: string; hide: string[] }>({ hide: [] });
  const cardFailed = useCallback(() => {
    const used = lastCard.current;
    lastCard.current = null;
    if (!used) return;
    if (used.fresh) void cardForm().then((m) => m.discardCard(used.id));
    setCardPrefs((prefs) => ({
      prefer: used.fresh ? "new" : used.id,
      hide: used.fresh ? [...prefs.hide, used.id] : prefs.hide,
    }));
  }, []);

  useEffect(() => {
    if (state.kind !== "loading") return;
    const controller = new AbortController();
    (async () => {
      const data = await graphql<CheckoutData, { orderId: string }>(CHECKOUT_QUERY, { orderId }, { signal: controller.signal });
      if (!data.viewer) return dispatch({ type: "signedOut" });
      if (!data.checkout) return dispatch({ type: "notFound" });
      const { order, fundingOptions } = data.checkout;
      setPayee(order.merchantName ?? null);
      setOffer(data.orderReward);
      // A reload while a card payment is in flight picks it back up.
      const remembered = order.status !== "CREATED" ? rememberedAttempt(orderId) : null;
      const attempt = remembered ? await loadAttempt(remembered, controller.signal) : null;
      dispatch({ type: "loaded", order, options: fundingOptions, attempt });
    })().catch((error: unknown) => {
      if (controller.signal.aborted) return;
      if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED") {
        markSignedOut();
        dispatch({ type: "signedOut" });
      } else if (error instanceof GraphQLRequestError && error.code === "NOT_FOUND") {
        dispatch({ type: "notFound" });
      } else {
        dispatch({ type: "loadFailed", message: error instanceof Error ? error.message : "Something went wrong." });
      }
    });
    return () => controller.abort();
  }, [state.kind, orderId]);

  // Follow a card attempt until it settles. The browser never decides the
  // outcome: J-Wallet's record (fed by Stripe) does.
  const processingId = state.kind === "processing" ? state.attempt.id : null;
  const slow = state.kind === "processing" && state.slow;
  useEffect(() => {
    if (!processingId) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const startedAt = Date.now();
    const actedOn = new Set<string>();
    const poll = async () => {
      try {
        const attempt = await loadAttempt(processingId);
        if (stopped || !attempt) return;
        dispatch({ type: "attemptUpdated", attempt });
        if (attemptEnded(attempt)) {
          forgetAttempt(orderId);
          if (!attemptSucceeded(attempt)) cardFailed();
          return;
        }
        if (attempt.status === "REQUIRES_ACTION" && attempt.clientSecret && !actedOn.has(attempt.clientSecret)) {
          const { handleCardAction } = await import("@/components/buyer/CardEntry");
          actedOn.add(attempt.clientSecret);
          const shown = await handleCardAction(attempt.clientSecret, {
            amount: attempt.amount,
            payee: payeeName.current ?? "the merchant",
          });
          setActionNote(shown ? null : "Your bank needs to confirm this payment. Reload this page to try again.");
        }
      } catch {
        // Keep polling: a failed read says nothing about the payment.
      }
      if (stopped) return;
      if (Date.now() - startedAt > SLOW_AFTER_MS) dispatch({ type: "slow" });
      timer = setTimeout(poll, Date.now() - startedAt > SLOW_AFTER_MS ? SLOW_POLL_MS : POLL_MS);
    };
    timer = setTimeout(poll, POLL_MS);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [processingId, orderId, cardFailed]);

  const usable = offer && !isZero(offer.usable) ? offer.usable : null;
  const pay = useCallback(async () => {
    if (state.kind !== "ready" || !state.selected) return;
    const fundingKind = state.selected;
    const reward = fundingKind === "WALLET" && useIt ? usable : null;
    let cardChoice: { stripePaymentMethodId?: string; savedPaymentMethodId?: string } = {};
    const option = state.options.find((o) => o.kind === fundingKind);
    dispatch({ type: "submit" });
    if (fundingKind === "CARD" || fundingKind === "SPLIT") {
      let choice;
      try {
        choice = await card.current?.choice();
      } catch (error) {
        choice = { error: error instanceof Error ? error.message : "Could not use this card." };
      }
      if (!choice || "error" in choice) {
        dispatch({ type: "rejected", error: { code: "INVALID", message: choice?.error ?? "Card entry is not ready." } });
        return;
      }
      cardChoice = "savedPaymentMethodId" in choice ? { savedPaymentMethodId: choice.savedPaymentMethodId } : choice;
      lastCard.current =
        "savedPaymentMethodId" in choice
          ? { id: choice.savedPaymentMethodId, fresh: Boolean(choice.fresh) }
          : { id: "new", fresh: false };
    }
    try {
      const { approveOrder } = await graphql<ApproveOrderData, ApproveOrderVariables>(APPROVE_ORDER_MUTATION, {
        input: {
          orderId,
          fundingKind,
          idempotencyKey: attemptKey(orderId),
          ...cardChoice,
          // Pin the wallet leg shown to the buyer, so a balance change in between
          // cannot silently move more onto the card.
          walletAmountMinor: fundingKind === "SPLIT" ? option?.walletAmount?.amountMinor : undefined,
          rewardMinor: reward?.amountMinor,
        },
      });
      const [error] = approveOrder.errors;
      if (error || !approveOrder.order) {
        // A definite refusal: nothing was charged, so the next attempt gets a new key.
        if (error?.code !== "RETRY") clearAttemptKey(orderId);
        if (error?.code !== "RETRY") cardFailed();
        dispatch({ type: "rejected", error: error ?? { code: "INTERNAL", message: "Payment was not completed." }, order: approveOrder.order });
        // Show what the reward is now, so the next try is for a price the buyer has seen.
        if (error?.code === "REWARD_CHANGED") {
          const fresh = await graphql<CheckoutData, { orderId: string }>(CHECKOUT_QUERY, { orderId }).catch(() => null);
          if (fresh?.checkout) {
            setOffer(fresh.orderReward);
            dispatch({ type: "refreshed", order: fresh.checkout.order, options: fresh.checkout.fundingOptions });
          }
        }
        return;
      }
      clearAttemptKey(orderId);
      if (approveOrder.paymentAttempt) {
        rememberAttempt(orderId, approveOrder.paymentAttempt.id);
        dispatch({
          type: "attemptStarted",
          order: approveOrder.order,
          attempt: approveOrder.paymentAttempt,
          plan: approveOrder.fundingPlan,
        });
      } else if (approveOrder.payment) {
        setOutcome(approveOrder.reward ?? null);
        dispatch({ type: "approved", order: approveOrder.order, payment: approveOrder.payment });
      }
    } catch (error) {
      // The outcome is unknown (network or server error). Keep the key so a
      // retry replays the same attempt instead of paying twice.
      const message = error instanceof Error ? error.message : "Something went wrong.";
      dispatch({ type: "rejected", error: { code: "RETRY", message: `${message} You can safely try again.` } });
    }
  }, [state, orderId, cardFailed, usable, useIt]);

  // The sign-in form is gone once it worked: carry on from the name of the shop being paid.
  const arrived = useRef(false);
  useEffect(() => {
    if (state.kind !== "ready" || !arrived.current) return;
    arrived.current = false;
    document.getElementById("checkout-title")?.focus({ preventScroll: true });
  }, [state.kind]);

  // A refusal can land under the pinned Pay bar on a phone: bring it into view.
  const failure = state.kind === "ready" ? state.error : null;
  useEffect(() => {
    if (!failure) return;
    const message = document.getElementById("checkout-error");
    message?.scrollIntoView({ block: "center", behavior: "smooth" });
    // The button that had focus was replaced while the card was charged, so carry on from what went wrong. A field
    // that asked for a correction keeps its focus.
    if (document.activeElement === document.body) message?.focus({ preventScroll: true });
  }, [failure]);

  switch (state.kind) {
    case "loading":
      return <CheckoutSkeleton />;
    case "signedOut":
      return (
        <div className="space-y-4">
          <OrderPreview orderId={orderId} onMissing={() => dispatch({ type: "notFound" })} />
          <SignInCard title="Sign in to pay" onSignedIn={() => {
              arrived.current = true;
              dispatch({ type: "reload" });
            }} />
        </div>
      );
    case "notFound":
      return (
        <StatusCard art="lost" title="Order not found">
          Check the link from the merchant, or ask them for a new one.
        </StatusCard>
      );
    case "loadFailed":
      return (
        <StatusCard
          art="cracked"
          title="Could not load this order"
          role="alert"
          action={
            <Button variant="outline" onClick={() => dispatch({ type: "reload" })}>
              <RotateCcw /> Try again
            </Button>
          }
        >
          {state.message}
        </StatusCard>
      );
    case "processing":
      return (
        <Card aria-live="polite" className={SURFACE}>
          <CardHeader className="items-center text-center">
            <span className="coin-turn mx-auto mb-2 block">
              <Coin name={state.order.merchantName ?? payee} className="size-20 text-3xl" />
            </span>
            <CardTitle className="font-display text-2xl">
              <h1>{state.attempt.status === "REQUIRES_ACTION" ? "Confirm with your bank" : "Processing your card"}</h1>
            </CardTitle>
            <CardDescription>
              {actionNote ??
                (slow
                  ? "This is taking longer than usual. Your card will not be charged twice; you can leave this page and come back."
                  : "This usually takes a few seconds.")}
            </CardDescription>
          </CardHeader>
          <CardContent>
            <OrderSummary order={state.order} />
          </CardContent>
        </Card>
      );
    case "paid":
      return (
        <Paid
          name={state.order.merchantName ?? payee ?? "this shop"}
          order={state.order}
          payment={state.payment}
          attempt={state.attempt}
          plan={state.plan ?? null}
          offer={offer}
          outcome={outcome}
        />
      );
    case "ready":
    case "paying": {
      const busy = state.kind === "paying";
      const canPay = payable(state.order) && state.selected !== null;
      const wallet = state.options.find((option) => option.kind === "WALLET");
      const fromBalance = state.selected === "WALLET";
      // Without the reward the balance may not be enough, and then there is nothing to choose.
      const optional = Boolean(wallet?.available && covers(wallet.available, state.order.amount));
      const using = usable !== null && (useIt || !optional);
      const balancePays = using ? afterReward(state.order.amount, usable) : state.order.amount;
      const due = fromBalance ? balancePays : state.order.amount;
      return (
        <Card className={cn(SURFACE, "overflow-hidden pt-0", payable(state.order) && "pb-0")}>
          <CardHeader className="bg-brand sheen gap-6 px-6 pt-6 pb-7 text-white">
            <Payee name={state.order.merchantName ?? payee} order={state.order} />
            <div className="space-y-2">
              <CardDescription className="text-xs font-semibold tracking-[0.12em] text-white/70 uppercase">Amount due</CardDescription>
              <CardTitle className="text-[3.4rem] leading-none font-semibold tracking-[-0.035em]">
                <RollingMoney amount={due} testId="amount-due" />
              </CardTitle>
              {fromBalance && using && (
                <p className="text-sm text-white/75">
                  {formatMoney(state.order.amount)} less your {formatMoney(usable)} reward
                </p>
              )}
            </div>
          </CardHeader>
          <CardContent className="space-y-6">
            {payable(state.order) ? (
              <form
                id="checkout-form"
                className="space-y-4"
                onSubmit={(event) => {
                  event.preventDefault();
                  void pay();
                }}
              >
                <fieldset disabled={busy} className="space-y-3">
                  <legend className="text-muted-foreground mb-3 text-xs font-semibold tracking-[0.12em] uppercase">Pay with</legend>
                  <RadioGroup
                    value={state.selected ?? ""}
                    onValueChange={(value) => dispatch({ type: "select", kind: value as FundingOption["kind"] })}
                    className="gap-3"
                  >
                    {offered(state.options).map((option) => (
                      <FundingOptionRow key={option.kind} option={option} amount={balancePays} checked={state.selected === option.kind} />
                    ))}
                  </RadioGroup>
                </fieldset>
                {offer && (
                  <CheckoutReward
                    offer={offer}
                    due={due}
                    fromBalance={fromBalance}
                    using={using}
                    onUse={
                      optional
                        ? (use) => {
                            // A different price is a different request. Paying twice is still impossible: the order takes one payment.
                            clearAttemptKey(orderId);
                            setUseIt(use);
                          }
                        : undefined
                    }
                    disabled={busy}
                  />
                )}
                {(state.selected === "CARD" || state.selected === "SPLIT") && (
                  <PaymentMethodPicker ref={card} disabled={busy} prefer={cardPrefs.prefer} hide={cardPrefs.hide} />
                )}
                {state.kind === "ready" && state.error && (
                  <Alert variant="destructive" id="checkout-error" tabIndex={-1} className="outline-none">
                    <AlertCircle />
                    <AlertTitle>{state.error.code === "RETRY" ? "We could not confirm the payment" : "Payment not completed"}</AlertTitle>
                    <AlertDescription>{state.error.message}</AlertDescription>
                  </Alert>
                )}
              </form>
            ) : (
              <>
                <OrderSummary order={state.order} />
                <Alert>
                  <AlertCircle />
                  <AlertTitle>This order cannot be paid here</AlertTitle>
                  <AlertDescription>It is {STATUS_LABEL[state.order.status].toLowerCase()}.</AlertDescription>
                </Alert>
              </>
            )}
          </CardContent>
          {payable(state.order) && (
            <CardFooter className="bg-card sticky bottom-0 z-10 flex-col gap-2 rounded-b-3xl pt-4 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:static sm:pb-6">
              <Button form="checkout-form" type="submit" size="xl" className="w-full" disabled={busy || !canPay} aria-busy={busy}>
                {busy ? <Loader2 className="animate-spin" /> : <ShieldCheck />}
                {busy ? "Paying…" : isZero(due) ? "Use your reward" : `Pay ${formatMoney(due)}`}
              </Button>
              <p className="text-muted-foreground text-center text-xs">Sandbox payment. No real money moves.</p>
            </CardFooter>
          )}
        </Card>
      );
    }
  }
}

function Payee({ name, order }: { name: string | null; order: Order }) {
  return (
    <div className="flex items-center gap-3">
      <MerchantAvatar name={name} className="ring-2 ring-white/40" />
      <div className="min-w-0">
        <h1 id="checkout-title" tabIndex={-1} className="truncate font-medium outline-none">{name ? `Pay ${name}` : "Pay this order"}</h1>
        <p className="truncate text-sm text-white/70">{orderLine(order)}</p>
      </div>
    </div>
  );
}

// Before sign-in: what is being paid and to whom, from the checkout link alone.
function OrderPreview({ orderId, onMissing }: { orderId: string; onMissing: () => void }) {
  const [order, setOrder] = useState<Order | null | undefined>(undefined);
  const [offer, setOffer] = useState<OrderReward | null>(null);
  const missing = useRef(onMissing);
  useEffect(() => {
    const controller = new AbortController();
    graphql<OrderPreviewData, { orderId: string }>(ORDER_PREVIEW_QUERY, { orderId }, { signal: controller.signal })
      // Nobody should sign in only to learn that the link leads nowhere.
      .then(({ orderPreview, orderReward }) => {
        if (!orderPreview) return missing.current();
        setOrder(orderPreview);
        setOffer(orderReward);
      })
      .catch(() => {
        if (!controller.signal.aborted) setOrder(null);
      });
    return () => controller.abort();
  }, [orderId]);

  if (order === undefined) return <Skeleton className="h-36 rounded-2xl" />;
  if (order === null) return null;
  return (
    <div className="bg-brand ring-foil sheen rise-in relative isolate overflow-hidden rounded-[2rem] p-6 text-white" data-testid="order-preview">
      <div className="flex items-center gap-3">
        <MerchantAvatar name={order.merchantName} className="ring-2 ring-white/40" />
        <div className="min-w-0">
          <h1 className="truncate font-medium">{order.merchantName ? `Pay ${order.merchantName}` : "Pay this order"}</h1>
          <p className="truncate text-sm text-white/75">{orderLine(order)}</p>
        </div>
      </div>
      <p className="tabular mt-7 text-[3rem] leading-none font-semibold tracking-[-0.035em]">{formatMoney(order.amount)}</p>
      <p className="mt-2 text-sm text-white/75">
        {payable(order) ? "Sign in below and pay in one tap." : `This order is ${STATUS_LABEL[order.status].toLowerCase()}.`}
      </p>
      {payable(order) && offer?.shop.program && (
        <p className="mt-4 flex items-center gap-2 border-t border-white/15 pt-4 text-sm font-medium" data-testid="preview-reward">
          <Award className="size-5 shrink-0" aria-hidden /> {offerText(offer.shop.program)}
        </p>
      )}
    </div>
  );
}

function CheckoutSkeleton() {
  return (
    <Card aria-busy="true" aria-label="Loading order" className={cn(SURFACE, "overflow-hidden pt-0")}>
      <div className="bg-brand space-y-7 p-6 pb-7">
        <div className="flex items-center gap-3">
          <Skeleton className="size-10 rounded-full bg-white/15" />
          <Skeleton className="h-5 w-40 bg-white/15" />
        </div>
        <Skeleton className="h-14 w-48 bg-white/15" />
      </div>
      <CardContent className="space-y-3">
        <Skeleton className="h-4 w-20" />
        <Skeleton className="h-18 w-full rounded-2xl" />
        <Skeleton className="h-18 w-full rounded-2xl" />
        <Skeleton className="mt-6 h-13 w-full rounded-full" />
      </CardContent>
    </Card>
  );
}

function StatusCard({
  art,
  title,
  children,
  action,
  role,
}: {
  art: ArtIconName;
  title: string;
  children: React.ReactNode;
  action?: React.ReactNode;
  role?: string;
}) {
  return (
    <Card role={role} className={SURFACE}>
      <CardHeader className="items-center text-center">
        <ArtIcon name={art} className="mx-auto mb-2 size-32" />
        <CardTitle className="font-display text-2xl">
          <h1>{title}</h1>
        </CardTitle>
        <CardDescription>{children}</CardDescription>
      </CardHeader>
      {action && <CardFooter className="justify-center">{action}</CardFooter>}
    </Card>
  );
}

// Paid: the shop's coin drops into the pocket, then the receipt feeds out of it.
function Paid({
  name,
  order,
  payment,
  attempt,
  plan,
  offer,
  outcome,
}: {
  name: string;
  order: Order;
  payment: { id: string; amount: Order["amount"] } | null;
  attempt: PaymentAttempt | null;
  plan: FundingPlan | null;
  offer: OrderReward | null;
  outcome: RewardOutcome | null;
}) {
  const authorized = attempt?.status === "AUTHORIZED";
  const used = outcome && !isZero(outcome.used) ? outcome.used : null;
  const total = payment?.amount ?? order.amount;
  const paid = used ? afterReward(total, used) : total;
  const free = isZero(paid);
  const amount = formatMoney(paid);
  const back = returnLink(order.returnUrl, order.id);
  const heading = useRef<HTMLHeadingElement>(null);
  // The form that had focus is gone, so say the outcome and start from here.
  useEffect(() => heading.current?.focus({ preventScroll: true }), []);
  const paidWith: [string, string][] =
    plan && attempt
      ? [
          ["From your balance", formatMoney(plan.walletAmount)],
          ["On your card", formatMoney(plan.cardAmount)],
        ]
      : [
          ...(used ? ([["Price", formatMoney(total)], ["Your reward", `−${formatMoney(used)}`]] as [string, string][]) : []),
          ...(free ? [] : ([["Paid with", payment ? "jwallet balance" : "Card"]] as [string, string][])),
        ];
  return (
    <div className="text-center">
      <div className="relative mx-auto h-44 w-40" aria-hidden>
        <span className="coin-drop absolute inset-x-0 top-3 mx-auto block w-fit">
          <Coin name={name} className="size-26 text-[2.6rem]" />
        </span>
        <PocketFront className="h-24 [--sag:0.95rem]" />
      </div>
      <h1 ref={heading} tabIndex={-1} className="font-display rise-in mt-6 text-[2.5rem] leading-[1.1] text-balance outline-none" style={{ "--i": 6 } as React.CSSProperties}>
        {authorized ? "Payment authorized" : free ? "This one was on them." : "Paid. That was it."}
      </h1>
      <p className="text-muted-foreground rise-in mx-auto mt-3 max-w-xs text-pretty" style={{ "--i": 7 } as React.CSSProperties}>
        {authorized ? `${name} takes the ${amount} when your order ships.` : free ? `Your reward covered it at ${name}.` : `${amount} is with ${name}.`}
      </p>
      <div className="relative mt-7">
        <div aria-hidden className="relative z-10 mx-2 h-3 rounded-full bg-gradient-to-b from-neutral-950 to-neutral-700 ring-1 ring-black/10 dark:ring-white/15" />
        <div className="-mt-1.5 overflow-hidden px-6 pb-8">
          <div className="print [--stamp-delay:2.15s]">
            <ReceiptPaper
              className="text-left"
              name={name}
              coin={<ReceiptCoin name={name} />}
              amount={amount}
              rows={[["Order", orderRef(order).replace(/^order\s+/i, "")], ...paidWith, ["Status", authorized ? "Authorized" : "Paid"]]}
              reference={payment?.id ?? attempt?.id ?? order.id}
              stamp={authorized ? undefined : "Paid"}
            />
          </div>
        </div>
      </div>
      {outcome && <RewardOutcomePanel offer={offer} outcome={outcome} />}
      {back && (
        <Button asChild size="xl" className="mb-2 w-full">
          <a href={back}>
            Back to {name} <ArrowRight />
          </a>
        </Button>
      )}
      <Button asChild size="xl" variant={back ? "ghost" : "default"} className="w-full">
        <Link href="/wallet">
          {back ? "View your wallet" : "Back to your wallet"} {!back && <ArrowRight />}
        </Link>
      </Button>
    </div>
  );
}

const STATUS_VARIANT = { CREATED: "secondary", APPROVED: "info", COMPLETED: "success", VOIDED: "outline" } as const;

function OrderSummary({ order }: { order: Order }) {
  return (
    <dl className="bg-muted/60 divide-border/60 divide-y rounded-xl text-sm">
      <div className="flex items-center justify-between gap-4 px-4 py-2.5">
        <dt className="text-muted-foreground">Order</dt>
        <dd className="truncate font-medium">{orderRef(order)}</dd>
      </div>
      <div className="flex items-center justify-between gap-4 px-4 py-2.5">
        <dt className="text-muted-foreground">Amount</dt>
        <dd className="tabular font-medium">{formatMoney(order.amount)}</dd>
      </div>
      <div className="flex items-center justify-between gap-4 px-4 py-2.5">
        <dt className="text-muted-foreground">Status</dt>
        <dd>
          <Badge variant={STATUS_VARIANT[order.status]}>{STATUS_LABEL[order.status]}</Badge>
        </dd>
      </div>
    </dl>
  );
}

function FundingOptionRow({ option, amount, checked }: { option: FundingOption; amount: Order["amount"]; checked: boolean }) {
  const id = `funding-${option.kind.toLowerCase()}`;
  const wallet = option.kind === "WALLET";
  const split = option.kind === "SPLIT";
  const Icon = wallet ? Wallet : split ? Layers : CreditCard;
  const label = wallet ? "jwallet balance" : split ? "Balance + card" : "Card";
  const hint =
    split && option.walletAmount && option.cardAmount
      ? `${formatMoney(option.walletAmount)} from your balance, ${formatMoney(option.cardAmount)} on a card`
      : wallet
        ? option.available && covers(option.available, amount)
          ? `Leaves ${formatMoney({ ...amount, amountMinor: String(BigInt(option.available.amountMinor) - BigInt(amount.amountMinor)) })}`
          : null
        : "A saved card or a new one";
  return (
    <Label
      htmlFor={id}
      className={cn(
        "hover:bg-muted/60 flex min-h-16 cursor-pointer items-center gap-3 rounded-2xl border p-4 font-normal transition-[color,background,box-shadow]",
        checked && "border-primary bg-primary/5 ring-primary/15 ring-4 hover:bg-primary/5",
        !option.enabled && "cursor-not-allowed opacity-60 hover:bg-transparent",
      )}
    >
      <RadioGroupItem id={id} value={option.kind} disabled={!option.enabled} aria-label={label} />
      <Icon className="text-muted-foreground size-5" aria-hidden />
      <span className="flex flex-1 flex-col gap-0.5">
        <span className="font-medium">{label}</span>
        {!option.enabled && option.disabledReason ? (
          <span className="text-muted-foreground text-xs">{option.disabledReason}</span>
        ) : (
          hint && <span className="text-muted-foreground text-xs">{hint}</span>
        )}
      </span>
      {wallet && option.available && <span className="tabular text-muted-foreground text-sm">{formatMoney(option.available)}</span>}
    </Label>
  );
}
