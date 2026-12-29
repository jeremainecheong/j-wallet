"use client";

import { useEffect, useRef, useState } from "react";
import { attemptEnded } from "@/app/(buyer)/checkout/[orderId]/checkoutState";
import { PAYMENT_ATTEMPT_QUERY, type PaymentAttempt, type PaymentAttemptData } from "@/graphql/checkout";
import { graphql } from "@/lib/graphql";

const POLL_MS = 1500;
const SLOW_POLL_MS = 5000;
const SLOW_AFTER_MS = 30_000;

// Follows a card payment until jwallet's record says how it ended, showing the bank's question on the way.
export function useCardPayment(first: PaymentAttempt | null, payee: string, onEnded: (attempt: PaymentAttempt) => void) {
  const [now, setNow] = useState<PaymentAttempt | null>(null);
  const [unanswered, setUnanswered] = useState(false);
  const ended = useRef(onEnded);
  useEffect(() => {
    ended.current = onEnded;
  });
  const id = first?.id;
  useEffect(() => {
    if (!id) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const startedAt = Date.now();
    const asked = new Set<string>();
    const look = async () => {
      try {
        const { paymentAttempt: attempt } = await graphql<PaymentAttemptData, { id: string }>(PAYMENT_ATTEMPT_QUERY, { id });
        if (stopped) return;
        if (attempt) {
          setNow(attempt);
          if (attemptEnded(attempt)) return ended.current(attempt);
          const secret = attempt.status === "REQUIRES_ACTION" ? attempt.clientSecret : null;
          if (secret && !asked.has(secret)) {
            asked.add(secret);
            const { handleCardAction } = await import("@/components/buyer/CardEntry");
            // Not awaited: the buyer may give up on the bank's question here instead.
            void handleCardAction(secret, { amount: attempt.amount, payee }).then((shown) => !stopped && setUnanswered(!shown));
          }
        }
      } catch {
        // Keep looking: a failed read says nothing about the payment.
      }
      if (!stopped) timer = setTimeout(look, Date.now() - startedAt > SLOW_AFTER_MS ? SLOW_POLL_MS : POLL_MS);
    };
    timer = setTimeout(look, 300);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [id, payee]);
  const attempt = now?.id === id ? now : first;
  return { asking: attempt?.status === "REQUIRES_ACTION", unanswered };
}
