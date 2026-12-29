"use client";

import { AlertCircle, Loader2 } from "@/components/icons";
import { useEffect, useRef, useState } from "react";
import { useOnce } from "@/components/buyer/useOnce";
import { toast } from "sonner";
import { handleCardAction } from "@/components/buyer/CardEntry";
import { PaymentMethodPicker, type PaymentMethodPickerHandle } from "@/components/buyer/PaymentMethodPicker";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import type { BankFunding } from "@/graphql/bank";
import {
  TOP_UP_WALLET_MUTATION,
  TOPUP_QUERY,
  WALLET_QUERY,
  type Topup,
  type TopUpWalletData,
  type TopUpWalletVariables,
  type TopupData,
  type Wallet,
  type WalletData,
} from "@/graphql/wallet";
import { isZero } from "@/lib/bank";
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney, type Money } from "@/lib/money";
import { cn } from "@/lib/utils";
import type { TopUpStart } from "./BankNews";
import { BankTopUp } from "./BankTopUp";
import { AmountField } from "./parts";
import { useIdempotencyKey } from "./useIdempotencyKey";

const POLL_MS = 1500;
const LIMIT_MINOR = BigInt(1_000_000);
// The least a card can be charged ($0.50); jwallet's API refuses less.
const LEAST_MINOR = BigInt(50);

type Keys = ReturnType<typeof useIdempotencyKey>;

type Props = {
  buyerId: string;
  wallet: Wallet;
  // Null for a guest, who has no bank to link, and while it loads.
  bank: BankFunding | null;
  // Where to begin when opened from a suggestion; null for the usual.
  start: TopUpStart | null;
  onDone: (wallet: Wallet) => void;
  onChanged: () => void;
  open: boolean;
  onOpenChange: (open: boolean) => void;
};

// Adds money from a bank or a card. Each time it opens it begins afresh, on the bank when one is linked.
export function TopUpDialog({ buyerId, wallet, bank, start, onDone, onChanged, open, onOpenChange }: Props) {
  const [busy, setBusy] = useState(false);
  // Kept while the sheet is closed, so a retry after a lost connection is still the same top-up.
  const keys = useIdempotencyKey();
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && onOpenChange(next)}>
      <DialogContent className="sm:max-w-md">
        <TopUp
          buyerId={buyerId}
          wallet={wallet}
          bank={bank}
          start={start}
          onDone={onDone}
          onChanged={onChanged}
          keys={keys}
          onBusy={setBusy}
          onClose={() => onOpenChange(false)}
        />
      </DialogContent>
    </Dialog>
  );
}

function TopUp({
  buyerId,
  wallet,
  bank,
  start,
  onDone,
  onChanged,
  keys,
  onBusy,
  onClose,
}: Omit<Props, "open" | "onOpenChange"> & { keys: Keys; onBusy: (busy: boolean) => void; onClose: () => void }) {
  const [from, setFrom] = useState(start?.from ?? (bank?.accounts.some((a) => !a.blocked) ? "bank" : "card"));
  const [amount, setAmount] = useState(start?.amount ?? "25");
  const parsed = parseMoney(amount, wallet.currency);
  const owes = bank !== null && !isZero(bank.owed);
  const field = <AmountField id="topup-amount" value={amount} onChange={setAmount} currency={wallet.currency} />;
  return (
    <div className="grid gap-4">
      <DialogHeader>
        <DialogTitle>Top up</DialogTitle>
        <DialogDescription>
          {from === "bank" ? "Free. Your bank takes a few days." : "In your balance as soon as your card is charged."} This is a sandbox, so no real money
          moves.
        </DialogDescription>
      </DialogHeader>
      {bank && !owes && (
        <div className="bg-foreground/6 grid grid-cols-2 gap-1 rounded-full p-1" role="group" aria-label="Top up from">
          {(["bank", "card"] as const).map((choice) => (
            <button
              key={choice}
              type="button"
              aria-pressed={from === choice}
              onClick={() => setFrom(choice)}
              className={cn(
                "focus-visible:ring-ring/50 h-10 rounded-full text-sm font-medium transition-colors outline-none focus-visible:ring-[3px]",
                from === choice ? "bg-card shadow-sm" : "text-muted-foreground hover:text-foreground",
              )}
            >
              {choice === "bank" ? "Bank" : "Card"}
            </button>
          ))}
        </div>
      )}
      {bank && !owes && from === "bank" ? (
        <BankTopUp bank={bank} amount={parsed} amountField={field} keys={keys} onBusy={onBusy} onChanged={onChanged} onClose={onClose} />
      ) : (
        <CardTopUp buyerId={buyerId} parsed={parsed} amountField={field} keys={keys} onDone={onDone} onBusy={onBusy} onClose={onClose} />
      )}
    </div>
  );
}

// The card is charged through Stripe (PaymentWorkflow), and the wallet is credited only once J-Wallet records the
// charge, so the form follows the top-up until it settles.
function CardTopUp({
  buyerId,
  parsed,
  amountField,
  keys,
  onDone,
  onBusy,
  onClose,
}: {
  buyerId: string;
  parsed: Money | null;
  amountField: React.ReactNode;
  keys: Keys;
  onDone: (wallet: Wallet) => void;
  onBusy: (busy: boolean) => void;
  onClose: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [following, setFollowing] = useState<Topup | null>(null);
  const card = useRef<PaymentMethodPickerHandle>(null);
  const [ready, setReady] = useState(false);
  const once = useOnce();
  // The parent's callbacks change every render; polling should not restart.
  const done = useRef({ onDone, close: onClose });
  useEffect(() => {
    done.current = { onDone, close: onClose };
  }, [onDone, onClose]);

  // Follow the top-up until Stripe's outcome is recorded.
  const followingId = following?.id ?? null;
  useEffect(() => {
    if (!followingId) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const actedOn = new Set<string>();
    const poll = async () => {
      try {
        const { topup } = await graphql<TopupData, { id: string }>(TOPUP_QUERY, { id: followingId });
        if (stopped || !topup) return;
        if (topup.status === "SUCCEEDED") {
          const { viewer } = await graphql<WalletData, { currency: string }>(WALLET_QUERY, { currency: topup.amount.currency });
          if (stopped || !viewer) return;
          done.current.onDone(viewer.wallet);
          toast.success(`Added ${formatMoney(topup.amount)} from your card`);
          setFollowing(null);
          done.current.close();
          return;
        }
        if (topup.status === "FAILED") {
          const reason = topup.paymentAttempt.failureMessage?.replace(/\.?$/, ".") ?? "";
          setError(`Your card was not charged and your balance is unchanged. ${reason}`.trim());
          setFollowing(null);
          return;
        }
        const secret = topup.paymentAttempt.clientSecret;
        if (topup.paymentAttempt.status === "REQUIRES_ACTION" && secret && !actedOn.has(secret)) {
          actedOn.add(secret);
          if (!(await handleCardAction(secret, { amount: topup.amount, payee: "your jwallet balance" }))) {
            setError("Your bank needs to confirm this payment. Close this window and try again.");
          }
        }
      } catch {
        // Keep following: a failed read says nothing about the top-up.
      }
      if (!stopped) timer = setTimeout(poll, POLL_MS);
    };
    timer = setTimeout(poll, POLL_MS);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [followingId, buyerId]);

  async function submit() {
    if (!parsed) return setError("Enter an amount more than zero, like 25 or 25.50.");
    if (BigInt(parsed.amountMinor) < LEAST_MINOR) return setError("Cards need at least $0.50.");
    if (BigInt(parsed.amountMinor) > LIMIT_MINOR) return setError("Top-ups are limited to $10,000.00 at a time in the sandbox.");
    setBusy(true);
    onBusy(true);
    setError(null);
    try {
      const choice = await card.current?.choice();
      if (!choice || "error" in choice) return setError(choice?.error ?? "Card entry is not ready.");
      // Only the card's id is sent: the picker's other notes about the choice are not part of the request.
      const paidWith =
        "savedPaymentMethodId" in choice
          ? { savedPaymentMethodId: choice.savedPaymentMethodId }
          : { stripePaymentMethodId: choice.stripePaymentMethodId };
      const input = { ...parsed, ...paidWith, idempotencyKey: keys.keyFor(`topup:${parsed.amountMinor}:${Object.values(paidWith)[0]}`) };
      const { topUpWallet } = await graphql<TopUpWalletData, TopUpWalletVariables>(TOP_UP_WALLET_MUTATION, { input });
      const [refusal] = topUpWallet.errors;
      keys.answered(refusal?.code);
      if (refusal || !topUpWallet.topup) return setError(refusal?.message ?? "The top-up did not start.");
      setFollowing(topUpWallet.topup);
    } catch (err) {
      setError(keys.unanswered(err));
    } finally {
      setBusy(false);
      onBusy(false);
    }
  }

  const processing = following !== null;
  return (
    <form
      onSubmit={(event) => {
        event.preventDefault();
        once(submit);
      }}
      noValidate
      className="grid gap-4"
    >
      {amountField}
      <PaymentMethodPicker ref={card} disabled={busy || processing} onReady={setReady} />
      {processing && (
        <Alert>
          <Loader2 className="animate-spin" />
          <AlertDescription>Charging your card. This usually takes a few seconds; closing this window does not cancel it.</AlertDescription>
        </Alert>
      )}
      {error && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertDescription>{error}</AlertDescription>
        </Alert>
      )}
      <Button type="submit" disabled={busy || processing || !ready} size="lg" className="w-full">
        {(busy || processing) && <Loader2 className="animate-spin" />}
        {parsed ? `Top up ${formatMoney(parsed)}` : "Top up"}
      </Button>
    </form>
  );
}
