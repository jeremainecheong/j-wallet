"use client";

import Link from "next/link";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import {
  APPROVE_ORDER_MUTATION,
  CHECKOUT_QUERY,
  DEMO_SIGN_IN_MUTATION,
  PAYMENT_ATTEMPT_QUERY,
  type ApproveOrderData,
  type ApproveOrderVariables,
  type CheckoutData,
  type DemoSignInData,
  type DemoSignInVariables,
  type FundingOption,
  type Order,
  type PaymentAttempt,
  type PaymentAttemptData,
} from "@/graphql/checkout";
import {
  attemptKey,
  clearAttemptKey,
  clearBuyerToken,
  forgetAttempt,
  rememberAttempt,
  rememberedAttempt,
  saveBuyerToken,
} from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { CardEntry, type CardEntryHandle } from "./CardEntry";
import { attemptEnded, checkoutReducer, payable } from "./checkoutState";
import styles from "./checkout.module.css";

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
  const card = useRef<CardEntryHandle>(null);
  const [actionNote, setActionNote] = useState<string | null>(null);

  useEffect(() => {
    if (state.kind !== "loading") return;
    const controller = new AbortController();
    (async () => {
      const data = await graphql<CheckoutData, { orderId: string }>(CHECKOUT_QUERY, { orderId }, { signal: controller.signal });
      if (!data.viewer) return dispatch({ type: "signedOut" });
      if (!data.checkout) return dispatch({ type: "notFound" });
      const { order, fundingOptions } = data.checkout;
      // A reload while a card payment is in flight picks it back up.
      const remembered = order.status !== "CREATED" ? rememberedAttempt(orderId) : null;
      const attempt = remembered ? await loadAttempt(remembered, controller.signal) : null;
      dispatch({ type: "loaded", order, options: fundingOptions, attempt });
    })().catch((error: unknown) => {
      if (controller.signal.aborted) return;
      if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED") {
        clearBuyerToken();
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
          return;
        }
        if (attempt.status === "REQUIRES_ACTION" && attempt.clientSecret && !actedOn.has(attempt.clientSecret)) {
          actedOn.add(attempt.clientSecret);
          const shown = await card.current?.handleNextAction(attempt.clientSecret);
          setActionNote(shown ? null : "Your bank needs to confirm this payment, which this sandbox page cannot show.");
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
  }, [processingId, orderId]);

  const pay = useCallback(async () => {
    if (state.kind !== "ready" || !state.selected) return;
    const fundingKind = state.selected;
    let stripePaymentMethodId: string | undefined;
    if (fundingKind === "CARD") {
      const method = await card.current?.paymentMethod();
      if (!method || "error" in method) {
        dispatch({ type: "submit" });
        dispatch({ type: "rejected", error: { code: "INVALID", message: method?.error ?? "Card entry is not ready." } });
        return;
      }
      stripePaymentMethodId = method.id;
    }
    dispatch({ type: "submit" });
    try {
      const { approveOrder } = await graphql<ApproveOrderData, ApproveOrderVariables>(APPROVE_ORDER_MUTATION, {
        input: { orderId, fundingKind, idempotencyKey: attemptKey(orderId), stripePaymentMethodId },
      });
      const [error] = approveOrder.errors;
      if (error || !approveOrder.order) {
        // A definite refusal: nothing was charged, so the next attempt gets a new key.
        if (error?.code !== "RETRY") clearAttemptKey(orderId);
        dispatch({ type: "rejected", error: error ?? { code: "INTERNAL", message: "Payment was not completed." }, order: approveOrder.order });
        return;
      }
      clearAttemptKey(orderId);
      if (approveOrder.paymentAttempt) {
        rememberAttempt(orderId, approveOrder.paymentAttempt.id);
        dispatch({ type: "attemptStarted", order: approveOrder.order, attempt: approveOrder.paymentAttempt });
      } else if (approveOrder.payment) {
        dispatch({ type: "approved", order: approveOrder.order, payment: approveOrder.payment });
      }
    } catch (error) {
      // The outcome is unknown (network or server error). Keep the key so a
      // retry replays the same attempt instead of paying twice.
      const message = error instanceof Error ? error.message : "Something went wrong.";
      dispatch({ type: "rejected", error: { code: "RETRY", message: `${message} You can safely try again.` } });
    }
  }, [state, orderId]);

  switch (state.kind) {
    case "loading":
      return <p className={styles.muted}>Loading order…</p>;
    case "signedOut":
      return <SignIn onSignedIn={() => dispatch({ type: "reload" })} />;
    case "notFound":
      return (
        <section className={styles.card}>
          <h1 className={styles.title}>Order not found</h1>
          <p className={styles.muted}>Check the link from the merchant, or ask them for a new one.</p>
        </section>
      );
    case "loadFailed":
      return (
        <section className={styles.card} role="alert">
          <h1 className={styles.title}>Could not load this order</h1>
          <p className={styles.muted}>{state.message}</p>
          <button className={styles.secondary} onClick={() => dispatch({ type: "reload" })}>
            Try again
          </button>
        </section>
      );
    case "processing":
      return (
        <section className={styles.card} aria-live="polite">
          <div className={styles.spinner} aria-hidden />
          <h1 className={styles.title}>
            {state.attempt.status === "REQUIRES_ACTION" ? "Confirm with your bank" : "Processing your card"}
          </h1>
          <OrderSummary order={state.order} />
          <p className={styles.muted}>
            {actionNote ??
              (slow
                ? "This is taking longer than usual. Your card will not be charged twice; you can leave this page and come back."
                : "This usually takes a few seconds.")}
          </p>
          {/* Hidden card entry keeps Stripe.js mounted for 3-D Secure. */}
          <div hidden>
            <CardEntry ref={card} disabled />
          </div>
        </section>
      );
    case "paid":
      return (
        <section className={styles.card}>
          <p className={styles.success} aria-hidden>
            ✓
          </p>
          <h1 className={styles.title}>{state.attempt?.status === "AUTHORIZED" ? "Payment authorized" : "Payment complete"}</h1>
          <OrderSummary order={state.order} />
          <Receipt payment={state.payment} attempt={state.attempt} />
          <Link href="/wallet">View your wallet</Link>
        </section>
      );
    case "ready":
    case "paying": {
      const busy = state.kind === "paying";
      const canPay = payable(state.order) && state.selected !== null;
      return (
        <section className={styles.card}>
          <h1 className={styles.title}>Pay {formatMoney(state.order.amount)}</h1>
          <OrderSummary order={state.order} />
          {payable(state.order) ? (
            <form
              onSubmit={(event) => {
                event.preventDefault();
                void pay();
              }}
            >
              <fieldset className={styles.options} disabled={busy}>
                <legend className={styles.legend}>Pay with</legend>
                {state.options.map((option) => (
                  <FundingOptionRow
                    key={option.kind}
                    option={option}
                    checked={state.selected === option.kind}
                    onSelect={() => dispatch({ type: "select", kind: option.kind })}
                  />
                ))}
              </fieldset>
              {state.selected === "CARD" && <CardEntry ref={card} disabled={busy} />}
              {state.kind === "ready" && state.error && (
                <p className={styles.error} role="alert">
                  {state.error.message}
                </p>
              )}
              <button className={styles.primary} type="submit" disabled={busy || !canPay} aria-busy={busy}>
                {busy ? "Paying…" : `Pay ${formatMoney(state.order.amount)}`}
              </button>
            </form>
          ) : (
            <p className={styles.muted}>This order cannot be paid here ({STATUS_LABEL[state.order.status].toLowerCase()}).</p>
          )}
        </section>
      );
    }
  }
}

function Receipt({ payment, attempt }: { payment: { id: string; amount: Order["amount"] } | null; attempt: PaymentAttempt | null }) {
  if (payment) {
    return (
      <p className={styles.muted}>
        Paid {formatMoney(payment.amount)} from your J-Wallet balance. Reference <code className={styles.code}>{payment.id}</code>
      </p>
    );
  }
  if (attempt) {
    const verb = attempt.status === "AUTHORIZED" ? "Authorized" : "Paid";
    const tail = attempt.status === "AUTHORIZED" ? " The merchant takes the payment when they ship." : "";
    return (
      <p className={styles.muted}>
        {verb} {formatMoney(attempt.amount)} by card.{tail} Reference <code className={styles.code}>{attempt.id}</code>
      </p>
    );
  }
  return null;
}

function OrderSummary({ order }: { order: Order }) {
  return (
    <dl className={styles.summary}>
      <div>
        <dt>Order</dt>
        <dd>{order.merchantReference || order.id}</dd>
      </div>
      <div>
        <dt>Amount</dt>
        <dd>{formatMoney(order.amount)}</dd>
      </div>
      <div>
        <dt>Status</dt>
        <dd>{STATUS_LABEL[order.status]}</dd>
      </div>
    </dl>
  );
}

function FundingOptionRow({ option, checked, onSelect }: { option: FundingOption; checked: boolean; onSelect: () => void }) {
  const id = `funding-${option.kind.toLowerCase()}`;
  const label = option.kind === "WALLET" ? "J-Wallet balance" : "Card";
  return (
    <label htmlFor={id} className={styles.option} data-disabled={!option.enabled || undefined}>
      <input id={id} type="radio" name="funding" value={option.kind} checked={checked} disabled={!option.enabled} onChange={onSelect} />
      <span className={styles.optionText}>
        <span>{label}</span>
        {option.available && <span className={styles.muted}>Available {formatMoney(option.available)}</span>}
        {!option.enabled && option.disabledReason && <span className={styles.muted}>{option.disabledReason}</span>}
      </span>
    </label>
  );
}

function SignIn({ onSignedIn }: { onSignedIn: () => void }) {
  const [buyerId, setBuyerId] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function signIn(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const { demoSignIn } = await graphql<DemoSignInData, DemoSignInVariables>(DEMO_SIGN_IN_MUTATION, {
        input: buyerId.trim() ? { buyerId: buyerId.trim() } : {},
      });
      saveBuyerToken(demoSignIn.token);
      onSignedIn();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in.");
      setBusy(false);
    }
  }

  return (
    <section className={styles.card}>
      <h1 className={styles.title}>Sign in to pay</h1>
      <p className={styles.muted}>Sandbox sign-in: enter a buyer id to reuse a wallet, or leave it blank for a new buyer.</p>
      <form onSubmit={signIn} className={styles.signIn}>
        <label htmlFor="buyer-id" className={styles.legend}>
          Buyer id (optional)
        </label>
        <input
          id="buyer-id"
          className={styles.input}
          value={buyerId}
          onChange={(event) => setBuyerId(event.target.value)}
          placeholder="00000000-0000-0000-0000-000000000000"
          autoComplete="off"
        />
        {error && (
          <p className={styles.error} role="alert">
            {error}
          </p>
        )}
        <button className={styles.primary} type="submit" disabled={busy}>
          {busy ? "Signing in…" : "Continue"}
        </button>
      </form>
    </section>
  );
}
