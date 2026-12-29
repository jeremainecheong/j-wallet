"use client";

import { AlertCircle, Loader2 } from "@/components/icons";
import { useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { handleCardAction } from "@/components/buyer/CardEntry";
import { PaymentMethodPicker, type PaymentMethodPickerHandle } from "@/components/buyer/PaymentMethodPicker";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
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
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney } from "@/lib/money";
import { useIdempotencyKey } from "./useIdempotencyKey";

const POLL_MS = 1500;
const LIMIT_MINOR = BigInt(1_000_000);
// The least a card can be charged ($0.50); jwallet's API refuses less.
const LEAST_MINOR = BigInt(50);

type Props = {
  buyerId: string;
  wallet: Wallet;
  // The amount to start from, when something is waiting to be paid.
  suggested?: string;
  onDone: (wallet: Wallet) => void;
  open: boolean;
  onOpenChange: (open: boolean) => void;
};

// Adds money to the wallet with a card. The card is charged through Stripe
// (PaymentWorkflow), and the wallet is credited only once J-Wallet records the
// charge, so the dialog follows the top-up until it settles.
export function TopUpDialog({ buyerId, wallet, suggested = "25", onDone, open, onOpenChange }: Props) {
  const [amount, setAmount] = useState(suggested);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [following, setFollowing] = useState<Topup | null>(null);
  const card = useRef<PaymentMethodPickerHandle>(null);
  const keys = useIdempotencyKey();
  const parsed = parseMoney(amount, wallet.currency);
  // The parent's callbacks change every render; polling should not restart.
  const done = useRef({ onDone, close: () => onOpenChange(false) });
  useEffect(() => {
    done.current = { onDone, close: () => onOpenChange(false) };
  }, [onDone, onOpenChange]);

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

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!parsed) return setError("Enter an amount more than zero, like 25 or 25.50.");
    if (BigInt(parsed.amountMinor) < LEAST_MINOR) return setError("Cards need at least $0.50.");
    if (BigInt(parsed.amountMinor) > LIMIT_MINOR) return setError("Top-ups are limited to $10,000.00 at a time in the sandbox.");
    setBusy(true);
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
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !topUpWallet.topup) return setError(refusal?.message ?? "The top-up did not start.");
      setFollowing(topUpWallet.topup);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
    }
  }

  const processing = following !== null;
  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        if (busy) return;
        onOpenChange(next);
        if (!next) {
          setFollowing(null);
          setError(null);
        }
      }}
    >
      <DialogContent className="sm:max-w-md">
        <form onSubmit={submit} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle>Top up by card</DialogTitle>
            <DialogDescription>
              The money is in your balance as soon as your card is charged. This is a sandbox, so no real money moves.
            </DialogDescription>
          </DialogHeader>
          <div className="grid gap-2">
            <Label htmlFor="topup-amount">Amount ({wallet.currency})</Label>
            <Input
              id="topup-amount"
              inputMode="decimal"
              value={amount}
              onChange={(event) => setAmount(event.target.value)}
              placeholder="0.00"
              autoComplete="off"
              className="tabular text-lg"
              disabled={busy || processing}
            />
          </div>
          <PaymentMethodPicker ref={card} disabled={busy || processing} />
          {processing && (
            <Alert>
              <Loader2 className="animate-spin" />
              <AlertDescription>
                Charging your card. This usually takes a few seconds; closing this window does not cancel it.
              </AlertDescription>
            </Alert>
          )}
          {error && (
            <Alert variant="destructive">
              <AlertCircle />
              <AlertDescription>{error}</AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            <Button type="submit" disabled={busy || processing} size="lg" className="w-full">
              {(busy || processing) && <Loader2 className="animate-spin" />}
              {parsed ? `Top up ${formatMoney(parsed)}` : "Top up"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
