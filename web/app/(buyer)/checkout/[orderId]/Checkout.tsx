"use client";

import Link from "next/link";
import { useCallback, useEffect, useReducer, useState } from "react";
import {
  APPROVE_ORDER_MUTATION,
  CHECKOUT_QUERY,
  DEMO_SIGN_IN_MUTATION,
  type ApproveOrderData,
  type ApproveOrderVariables,
  type CheckoutData,
  type DemoSignInData,
  type DemoSignInVariables,
  type FundingOption,
  type Order,
} from "@/graphql/checkout";
import { attemptKey, clearAttemptKey, clearBuyerToken, saveBuyerToken } from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { checkoutReducer, payable } from "./checkoutState";
import styles from "./checkout.module.css";

const STATUS_LABEL = { CREATED: "Awaiting payment", APPROVED: "Approved", COMPLETED: "Paid", VOIDED: "Cancelled" } as const;

export function Checkout({ orderId }: { orderId: string }) {
  const [state, dispatch] = useReducer(checkoutReducer, { kind: "loading" });

  useEffect(() => {
    if (state.kind !== "loading") return;
    const controller = new AbortController();
    graphql<CheckoutData, { orderId: string }>(CHECKOUT_QUERY, { orderId }, { signal: controller.signal })
      .then((data) => {
        if (!data.viewer) dispatch({ type: "signedOut" });
        else if (!data.checkout) dispatch({ type: "notFound" });
        else dispatch({ type: "loaded", order: data.checkout.order, options: data.checkout.fundingOptions });
      })
      .catch((error: unknown) => {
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

  const pay = useCallback(async () => {
    if (state.kind !== "ready" || !state.selected) return;
    const fundingKind = state.selected;
    dispatch({ type: "submit" });
    try {
      const { approveOrder } = await graphql<ApproveOrderData, ApproveOrderVariables>(APPROVE_ORDER_MUTATION, {
        input: { orderId, fundingKind, idempotencyKey: attemptKey(orderId) },
      });
      const [error] = approveOrder.errors;
      if (error || !approveOrder.order || !approveOrder.payment) {
        // A definite refusal: nothing was charged, so the next attempt gets a new key.
        if (error?.code !== "RETRY") clearAttemptKey(orderId);
        dispatch({ type: "rejected", error: error ?? { code: "INTERNAL", message: "Payment was not completed." }, order: approveOrder.order });
        return;
      }
      clearAttemptKey(orderId);
      dispatch({ type: "approved", order: approveOrder.order, payment: approveOrder.payment });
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
    case "paid":
      return (
        <section className={styles.card}>
          <p className={styles.success} aria-hidden>
            ✓
          </p>
          <h1 className={styles.title}>Payment complete</h1>
          <OrderSummary order={state.order} />
          {state.payment && (
            <p className={styles.muted}>
              Paid {formatMoney(state.payment.amount)}
              {state.payment.fundingKind === "WALLET" ? " from your J-Wallet balance" : " by card"}. Reference{" "}
              <code className={styles.code}>{state.payment.id}</code>
            </p>
          )}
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
