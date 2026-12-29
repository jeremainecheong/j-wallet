"use client";

import dynamic from "next/dynamic";
import { useImperativeHandle, useRef, useState, type Ref } from "react";
import { FundingOptionRow } from "@/app/(buyer)/checkout/[orderId]/parts";
import { useSavedCards } from "@/app/(buyer)/wallet/useSavedCards";
import { brandName } from "@/components/buyer/CardBrand";
import type { PaymentMethodPickerHandle } from "@/components/buyer/PaymentMethodPicker";
import { useReady } from "@/components/buyer/useReady";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { RadioGroup } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import type { FundingOption } from "@/graphql/checkout";
import type { HowToPay, PayWith as Method, SubscriptionBuyer } from "@/graphql/subscriptions";
import { covers, type Money } from "@/lib/money";
import { isZero } from "@/lib/rewards";

// Card entry and Stripe load only for a buyer who pays by card.
const PaymentMethodPicker = dynamic(() => import("@/components/buyer/PaymentMethodPicker").then((m) => m.PaymentMethodPicker), {
  ssr: false,
  loading: () => <Skeleton className="h-24 rounded-xl" />,
});

// fresh: a card saved by this very choice, to be dropped again if the payment fails.
export type Choice = HowToPay & { fresh?: true };
export type PayWithHandle = { choice(): Promise<Choice | { error: string }> };

// What pays from now on: the balance, with or without a card behind it, or a saved card. due is what is taken right away.
export function PayWith({
  ref,
  viewer,
  due,
  disabled,
  current,
  onReady,
}: {
  ref: Ref<PayWithHandle>;
  viewer: SubscriptionBuyer;
  due: Money;
  disabled: boolean;
  current?: { payWith: Method; cardId: string | null };
  onReady: (ready: boolean) => void;
}) {
  const { available } = viewer.wallet;
  const enough = isZero(due) || covers(available, due);
  const [method, setMethod] = useState<Method>(current?.payWith ?? (enough || !viewer.email ? "WALLET" : "CARD"));
  const [backUp, setBackUp] = useState(current?.payWith === "WALLET" && current.cardId !== null);
  const { cards, failed } = useSavedCards(viewer.email !== null);
  const [cardReady, setCardReady] = useState(false);
  // A card behind the balance has to be known, or it would be left out.
  useReady(method === "CARD" ? cardReady : !backUp || cards !== null || failed, onReady);
  const picker = useRef<PaymentMethodPickerHandle>(null);
  const spare = cards?.find((card) => card.id === current?.cardId) ?? cards?.find((card) => card.isDefault) ?? cards?.[0];

  useImperativeHandle(
    ref,
    () => ({
      async choice() {
        if (method === "WALLET") return { payWith: "WALLET", ...(backUp && spare ? { savedPaymentMethodId: spare.id } : {}) };
        const picked = await picker.current?.choice();
        if (!picked) return { error: "Card entry is not ready." };
        if ("error" in picked) return picked;
        if (!("savedPaymentMethodId" in picked)) return { error: "Sign in with your email to keep a card." };
        return { payWith: "CARD", savedPaymentMethodId: picked.savedPaymentMethodId, ...(picked.fresh ? { fresh: true as const } : {}) };
      },
    }),
    [method, backUp, spare],
  );

  const options: FundingOption[] = [
    { kind: "WALLET", walletId: null, available, enabled: enough, disabledReason: enough ? null : "Not enough for the first payment. Top up, or use a card" },
    { kind: "CARD", walletId: null, available: null, enabled: viewer.email !== null, disabledReason: viewer.email ? null : "Sign in with your email to use a card" },
  ];
  return (
    <div className="space-y-3">
      <fieldset disabled={disabled}>
        <legend className="text-muted-foreground mb-3 text-xs font-semibold tracking-[0.12em] uppercase">Pay with</legend>
        <RadioGroup value={method} onValueChange={(value) => setMethod(value as Method)} className="gap-3">
          {options.map((option) => (
            <FundingOptionRow
              key={option.kind}
              option={option}
              amount={due}
              checked={method === option.kind}
              note={option.kind === "WALLET" && isZero(due) ? "Taken from your balance each time" : undefined}
            />
          ))}
        </RadioGroup>
      </fieldset>
      {method === "WALLET" && spare && (
        <div className="flex items-start gap-3 px-1">
          <Checkbox id="back-up-card" checked={backUp} onCheckedChange={(next) => setBackUp(next === true)} disabled={disabled} className="mt-0.5" />
          <Label htmlFor="back-up-card" className="text-sm leading-snug font-normal">
            Use my {brandName(spare.brand)} ending {spare.last4} when my balance is too low
          </Label>
        </div>
      )}
      {method === "CARD" && <PaymentMethodPicker ref={picker} disabled={disabled} keep current={current?.cardId} onReady={setCardReady} />}
    </div>
  );
}
