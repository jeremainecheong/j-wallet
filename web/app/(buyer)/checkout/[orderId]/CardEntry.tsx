"use client";

// Card entry for checkout. With NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY set, card
// details go from the browser straight to Stripe through Stripe Elements and
// only a PaymentMethod id (pm_...) reaches J-Wallet. Without a key (local
// runs against the Stripe fake) the buyer picks one of Stripe's test
// PaymentMethods, which the fake and Stripe's sandbox both accept.
import { CardElement, Elements, useElements, useStripe } from "@stripe/react-stripe-js";
import { loadStripe, type Stripe } from "@stripe/stripe-js";
import { useImperativeHandle, useState, type Ref } from "react";
import styles from "./checkout.module.css";

export type CardEntryHandle = {
  // A PaymentMethod id, or an error message for the buyer.
  paymentMethod(): Promise<{ id: string } | { error: string }>;
  // Shows Stripe's 3-D Secure challenge. False when this page cannot.
  handleNextAction(clientSecret: string): Promise<boolean>;
};

const publishableKey = process.env.NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY ?? "";
let stripePromise: Promise<Stripe | null> | null = null;
const getStripe = () => (stripePromise ??= loadStripe(publishableKey));

export const TEST_CARDS = [
  { id: "pm_card_visa", label: "Visa ending 4242 (succeeds)" },
  { id: "pm_card_mastercard", label: "Mastercard ending 4444 (succeeds)" },
  { id: "pm_card_chargeDeclined", label: "Declined card" },
  { id: "pm_card_chargeDeclinedInsufficientFunds", label: "Declined: insufficient funds" },
] as const;

export function CardEntry({ ref, disabled }: { ref: Ref<CardEntryHandle>; disabled: boolean }) {
  if (publishableKey) {
    return (
      <Elements stripe={getStripe()}>
        <StripeCardFields ref={ref} disabled={disabled} />
      </Elements>
    );
  }
  return <TestCardPicker ref={ref} disabled={disabled} />;
}

function StripeCardFields({ ref, disabled }: { ref: Ref<CardEntryHandle>; disabled: boolean }) {
  const stripe = useStripe();
  const elements = useElements();

  useImperativeHandle(
    ref,
    () => ({
      async paymentMethod() {
        const card = elements?.getElement(CardElement);
        if (!stripe || !card) return { error: "Card entry is still loading. Try again in a moment." };
        const { paymentMethod, error } = await stripe.createPaymentMethod({ type: "card", card });
        return paymentMethod ? { id: paymentMethod.id } : { error: error?.message ?? "Check your card details." };
      },
      async handleNextAction(clientSecret) {
        if (!stripe) return false;
        // The outcome is read back from J-Wallet, never trusted from here.
        await stripe.handleNextAction({ clientSecret });
        return true;
      },
    }),
    [stripe, elements],
  );

  return (
    <div className={styles.cardField}>
      <CardElement options={{ disabled, hidePostalCode: true, style: { base: { fontSize: "16px" } } }} />
    </div>
  );
}

function TestCardPicker({ ref, disabled }: { ref: Ref<CardEntryHandle>; disabled: boolean }) {
  const [card, setCard] = useState<string>(TEST_CARDS[0].id);

  useImperativeHandle(
    ref,
    () => ({
      async paymentMethod() {
        return { id: card };
      },
      async handleNextAction() {
        return false;
      },
    }),
    [card],
  );

  return (
    <div className={styles.cardField}>
      <label htmlFor="test-card" className={styles.legend}>
        Test card
      </label>
      <select id="test-card" className={styles.input} value={card} disabled={disabled} onChange={(e) => setCard(e.target.value)}>
        {TEST_CARDS.map((c) => (
          <option key={c.id} value={c.id}>
            {c.label}
          </option>
        ))}
      </select>
      <p className={styles.hint}>Sandbox: no publishable key is set, so pick one of Stripe&apos;s test cards.</p>
    </div>
  );
}
