"use client";

// Card entry for checkout. With NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY set, card
// details go from the browser straight to Stripe through Stripe Elements and
// only a PaymentMethod id (pm_...) reaches J-Wallet. Without a key the form
// takes Stripe's test card numbers only and turns them into the matching test
// PaymentMethod in the browser, so no digits are sent anywhere.
import { CardElement, Elements, useElements, useStripe } from "@stripe/react-stripe-js";
// The pure entry point loads Stripe.js only when loadStripe is called, so
// pages without a publishable key make no request to js.stripe.com.
import type { Stripe } from "@stripe/stripe-js";
import { loadStripe } from "@stripe/stripe-js/pure";
import { useId, useImperativeHandle, useState, type Ref } from "react";
import { ChevronDownIcon, CreditCard } from "@/components/icons";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  TEST_CARDS,
  cardBrand,
  formatCardNumber,
  formatExpiry,
  testPaymentMethod,
  type CardFields,
} from "@/lib/testCards";
import { askBank, type BankDetails } from "./BankStep";
import { CardBrand, brandName } from "./CardBrand";
import { useReady } from "./useReady";

export type CardEntryHandle = {
  // A PaymentMethod id, or an error message for the buyer.
  paymentMethod(): Promise<{ id: string } | { error: string }>;
};

const publishableKey = process.env.NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY ?? "";
let stripePromise: Promise<Stripe | null> | null = null;
const getStripe = () => (stripePromise ??= loadStripe(publishableKey));

// Shows the bank's 3-D Secure step for a PaymentIntent: Stripe's own when a
// publishable key is set, ours otherwise. Needs no card form, so it works for
// saved and new cards alike. False when this page cannot show it. The outcome
// is read back from J-Wallet, never trusted from here.
export async function handleCardAction(clientSecret: string, details: BankDetails): Promise<boolean> {
  if (!publishableKey) return askBank(clientSecret, details);
  const stripe = await getStripe();
  if (!stripe) return false;
  await stripe.handleNextAction({ clientSecret });
  return true;
}

type Fields = { ref: Ref<CardEntryHandle>; disabled: boolean; onReady?: (ready: boolean) => void };

export function CardEntry({ ref, disabled, onReady }: Fields) {
  if (publishableKey) {
    return (
      <Elements stripe={getStripe()}>
        <StripeCardFields ref={ref} disabled={disabled} onReady={onReady} />
      </Elements>
    );
  }
  return <TestCardForm ref={ref} disabled={disabled} onReady={onReady} />;
}

function StripeCardFields({ ref, disabled, onReady }: Fields) {
  const stripe = useStripe();
  const elements = useElements();
  const [shown, setShown] = useState(false);
  useReady(shown && stripe !== null, onReady);

  useImperativeHandle(
    ref,
    () => ({
      async paymentMethod() {
        const card = elements?.getElement(CardElement);
        if (!stripe || !card) return { error: "Card entry is still loading. Try again in a moment." };
        const { paymentMethod, error } = await stripe.createPaymentMethod({ type: "card", card });
        return paymentMethod ? { id: paymentMethod.id } : { error: error?.message ?? "Check your card details." };
      },
    }),
    [stripe, elements],
  );

  return (
    <div className="border-input dark:bg-input/30 rounded-md border px-3 py-3 shadow-xs">
      <CardElement onReady={() => setShown(true)} options={{ disabled, hidePostalCode: true, style: { base: { fontSize: "16px", color: textColor() } } }} />
    </div>
  );
}

function TestCardForm({ ref, disabled, onReady }: Fields) {
  useReady(true, onReady);
  const id = useId();
  const [card, setCard] = useState<CardFields>({ number: "", expiry: "", cvc: "" });
  // The field to correct; the caller shows the message.
  const [invalid, setInvalid] = useState<keyof CardFields | null>(null);
  const brand = cardBrand(card.number);

  useImperativeHandle(
    ref,
    () => ({
      async paymentMethod() {
        const result = testPaymentMethod(card);
        if ("id" in result) return result;
        setInvalid(result.field);
        document.getElementById(`${id}-${result.field}`)?.focus();
        return { error: result.message };
      },
    }),
    [card, id],
  );

  const change = (field: keyof CardFields, value: string) => {
    setCard((c) => ({ ...c, [field]: value }));
    setInvalid((f) => (f === field ? null : f));
  };
  const field = (name: keyof CardFields) => ({
    id: `${id}-${name}`,
    value: card[name],
    disabled,
    inputMode: "numeric" as const,
    // Only test cards work here, so keep the browser from offering a real one.
    autoComplete: "off",
    "aria-invalid": invalid === name || undefined,
  });

  return (
    <div className="space-y-4">
      <div className="space-y-2">
        <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1">
          <Label htmlFor={`${id}-number`}>Card number</Label>
          <DropdownMenu>
            <DropdownMenuTrigger
              disabled={disabled}
              className="text-muted-foreground hover:text-foreground focus-visible:ring-ring/50 -mx-1.5 -my-1.5 inline-flex min-h-8 items-center gap-1 rounded-md px-1.5 text-sm underline underline-offset-4 outline-none focus-visible:ring-[3px]"
            >
              Fill in a test card <ChevronDownIcon className="size-4" aria-hidden />
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="w-72">
              {TEST_CARDS.filter((c) => c.label).map((c) => (
                <DropdownMenuItem
                  key={c.number}
                  onSelect={() => {
                    setCard({ number: formatCardNumber(c.number), expiry: "12 / 34", cvc: "123" });
                    setInvalid(null);
                  }}
                >
                  <CardBrand brand={c.brand} />
                  <span className="flex flex-col">
                    <span>{c.label}</span>
                    <span className="text-muted-foreground text-xs">
                      {brandName(c.brand)} ending {c.number.slice(-4)}
                    </span>
                  </span>
                </DropdownMenuItem>
              ))}
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
        <div className="relative">
          <Input
            {...field("number")}
            onChange={(e) => change("number", formatCardNumber(e.target.value))}
            placeholder="1234 1234 1234 1234"
            className="tabular h-12 pr-16"
          />
          <span className="pointer-events-none absolute inset-y-0 right-2.5 grid place-items-center">
            {brand ? <CardBrand brand={brand} /> : <CreditCard className="text-muted-foreground size-5" aria-hidden />}
          </span>
        </div>
      </div>
      <div className="grid grid-cols-2 gap-3">
        <div className="space-y-2">
          <Label htmlFor={`${id}-expiry`}>Expiry</Label>
          <Input
            {...field("expiry")}
            onChange={(e) => change("expiry", formatExpiry(e.target.value))}
            placeholder="MM / YY"
            className="tabular h-12"
          />
        </div>
        <div className="space-y-2">
          <Label htmlFor={`${id}-cvc`}>Security code</Label>
          <Input
            {...field("cvc")}
            onChange={(e) => change("cvc", e.target.value.replace(/\D/g, "").slice(0, brand === "amex" ? 4 : 3))}
            placeholder={brand === "amex" ? "1234" : "123"}
            className="tabular h-12"
          />
        </div>
      </div>
    </div>
  );
}

// Stripe's iframe cannot read our CSS variables, so pass the text colour in.
function textColor(): string {
  if (typeof document === "undefined") return "#161a17";
  return document.documentElement.classList.contains("dark") ? "#ffffff" : "#161a17";
}
