"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { GiftFace } from "@/components/gifts/GiftFace";
import { ArrowRight, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { BUY_GIFT_CARD_MUTATION, type BuyGiftCardData, type BuyGiftCardInput, type GiftShop } from "@/graphql/giftCards";
import { rememberGift } from "@/lib/buyerSession";
import { giftAmount, usualAmounts } from "@/lib/giftCards";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { plainMoney } from "@/lib/rewards";
import { cn } from "@/lib/utils";
import { TILE, TILE_ON } from "../../checkout/[orderId]/parts";
import { MoveError } from "../../wallet/parts";
import { useIdempotencyKey } from "../../wallet/useIdempotencyKey";

const MESSAGE_LENGTH = 200;
const OTHER = "other";

const pick = (on: boolean) => cn(TILE, "has-focus-visible:ring-ring/50 cursor-pointer has-focus-visible:ring-[3px]", on ? TILE_ON : "hover:bg-muted");

// Making a gift card: the card itself, filling in as they type, beside the form. Then it is paid for like anything else.
export function GiveCard({ code, shop }: { code: string; shop: GiftShop }) {
  const router = useRouter();
  const keys = useIdempotencyKey();
  const usual = usualAmounts(shop);
  const [chosen, setChosen] = useState(usual[Math.min(1, usual.length - 1)]?.amountMinor ?? OTHER);
  const [typed, setTyped] = useState("");
  const [words, setWords] = useState({ toName: "", fromName: "", message: "" });
  const [byEmail, setByEmail] = useState(false);
  const [toEmail, setToEmail] = useState("");
  const [sending, setBusy] = useState(false);
  const [leaving, leave] = useTransition();
  const busy = sending || leaving;
  const [error, setError] = useState<string | null>(null);

  const ready = usual.find(({ amountMinor }) => amountMinor === chosen);
  const amount = ready ? { amount: ready } : giftAmount(typed, shop);
  const wrongAmount = "problem" in amount && typed.trim() ? amount.problem : null;
  const word = (name: keyof typeof words) => ({
    id: `gift-${name}`,
    value: words[name],
    disabled: busy,
    autoComplete: "off",
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setWords((all) => ({ ...all, [name]: event.target.value })),
  });

  async function buy() {
    if ("problem" in amount) return setError(amount.problem);
    setBusy(true);
    setError(null);
    const input = { shopCode: code, amountMinor: amount.amount.amountMinor, ...words, toEmail: byEmail ? toEmail.trim() : "" };
    try {
      const { buyGiftCard: answer } = await graphql<BuyGiftCardData, { input: BuyGiftCardInput }>(BUY_GIFT_CARD_MUTATION, {
        input: { ...input, idempotencyKey: keys.keyFor(JSON.stringify(input)) },
      });
      const [refusal] = answer.errors;
      keys.answered(refusal?.code);
      if (answer.order) {
        if (answer.token) rememberGift(answer.order.id, answer.token);
        const { id } = answer.order;
        leave(() => router.push(`/checkout/${id}`));
      } else setError(refusal?.message ?? "That did not go through.");
    } catch (reason) {
      setError(keys.unanswered(reason));
    }
    setBusy(false);
  }

  return (
    <div className="grid items-start gap-x-16 gap-y-9 lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
      <GiftFace shop={shop.merchantName} amount={"amount" in amount ? formatMoney(amount.amount) : formatMoney({ ...shop.least, amountMinor: "0" })} {...words} className="lg:sticky lg:top-24" />
      <div>
        <h1 className="font-display text-[2.35rem] leading-[1.04] text-balance break-words md:text-[2.75rem]">Give a gift card for {shop.merchantName}</h1>
        <p className="text-muted-foreground mt-3 mb-8 text-lg text-pretty">They can spend it all at once or bit by bit. It never runs out.</p>
      <form
        className="space-y-7"
        onSubmit={(event) => {
          event.preventDefault();
          void buy();
        }}
      >
        <fieldset disabled={busy} className="min-w-0">
          <legend className="mb-3 font-semibold">How much?</legend>
          <div className="big-text:grid-cols-2 grid grid-cols-4 gap-2.5">
            {[...usual.map((money) => ({ value: money.amountMinor, label: plainMoney(money) })), { value: OTHER, label: "Other" }].map(({ value, label }) => (
              <label key={value} className={cn(pick(chosen === value), "tabular min-h-14 items-center px-1 font-semibold")}>
                <input type="radio" name="amount" value={value} checked={chosen === value} onChange={() => setChosen(value)} className="sr-only" />
                {label}
              </label>
            ))}
          </div>
          {!ready && (
            <div className="mt-3 grid gap-2">
              <Label htmlFor="gift-amount">Amount ({shop.least.currency})</Label>
              <Input
                id="gift-amount"
                autoFocus
                inputMode="decimal"
                autoComplete="off"
                placeholder="30.00"
                maxLength={9}
                value={typed}
                aria-invalid={wrongAmount !== null || undefined}
                aria-describedby="gift-amount-help"
                onChange={(event) => setTyped(event.target.value)}
                className="h-13 text-base"
              />
              <p id="gift-amount-help" role="status" className="text-muted-foreground text-sm">
                {wrongAmount ?? `From ${plainMoney(shop.least)} to ${plainMoney(shop.most)}`}
              </p>
            </div>
          )}
        </fieldset>
        <div className="big-text:grid-cols-1 grid grid-cols-2 gap-3">
          <div className="grid gap-2">
            <Label htmlFor="gift-toName">For</Label>
            <Input {...word("toName")} maxLength={60} placeholder="Ana" className="h-13 text-base" />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="gift-fromName">From</Label>
            <Input {...word("fromName")} maxLength={60} placeholder="Theo" className="h-13 text-base" />
          </div>
        </div>
        <div className="grid gap-2">
          <Label htmlFor="gift-message">Message (optional)</Label>
          <Textarea {...word("message")} maxLength={MESSAGE_LENGTH} rows={3} placeholder="Happy birthday!" className="text-base" />
          {words.message.length > MESSAGE_LENGTH - 40 && (
            <p className="text-muted-foreground text-sm" role="status">
              {MESSAGE_LENGTH - words.message.length} characters left
            </p>
          )}
        </div>
        <fieldset disabled={busy} className="min-w-0">
          <legend className="mb-3 font-semibold">How do they get it?</legend>
          <div className="big-text:grid-cols-1 grid grid-cols-2 gap-2.5">
            {[
              { value: false, label: "I pass it on", hint: "You get a link to send" },
              { value: true, label: "By email", hint: "As soon as you have paid" },
            ].map(({ value, label, hint }) => (
              <label key={label} className={pick(byEmail === value)}>
                <input type="radio" name="delivery" checked={byEmail === value} onChange={() => setByEmail(value)} className="sr-only" />
                <span className="font-semibold">{label}</span>
                <span className="text-muted-foreground text-sm">{hint}</span>
              </label>
            ))}
          </div>
          {byEmail && (
            <div className="mt-3 grid gap-2">
              <Label htmlFor="gift-email">Their email address</Label>
              <Input id="gift-email" type="email" inputMode="email" autoComplete="off" required value={toEmail} onChange={(event) => setToEmail(event.target.value)} placeholder="ana@example.com" className="h-13 text-base" />
            </div>
          )}
        </fieldset>
        <MoveError message={error} />
        <Button type="submit" size="xl" className="w-full" disabled={busy || "problem" in amount} aria-busy={busy}>
          {busy && <Loader2 className="animate-spin" />}
          {"amount" in amount ? `Continue with ${formatMoney(amount.amount)}` : "Continue"} {!busy && <ArrowRight />}
        </Button>
        <p className="text-muted-foreground text-pretty">You need no account. {shop.merchantName} can refund whatever has not been spent.</p>
      </form>
      </div>
    </div>
  );
}
