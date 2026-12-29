"use client";

// Topping up from a bank: what is usable now, what comes later and when, said before the money moves and again after.
import { AlertCircle, Loader2, Plus } from "@/components/icons";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ChoiceRow } from "@/components/buyer/PaymentMethodPicker";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  BANK_TOPUP_QUERY,
  TOP_UP_FROM_BANK_MUTATION,
  type BankAccount,
  type BankFunding,
  type BankTopup,
  type BankTopupData,
  type TopUpFromBankData,
  type TopUpFromBankVariables,
} from "@/graphql/bank";
import { dayInWords, isZero, split } from "@/lib/bank";
import { graphql } from "@/lib/graphql";
import { formatMoney, type Money } from "@/lib/money";
import { BankMark, LinkBankForm } from "./LinkBankForm";
import type { useIdempotencyKey } from "./useIdempotencyKey";

const POLL_MS = 1000;
const LEAST_MINOR = BigInt(100);
const LIMIT_MINOR = BigInt(1_000_000);

export function BankTopUp({
  bank,
  amount,
  amountField,
  keys,
  onBusy,
  onChanged,
  onClose,
}: {
  bank: BankFunding;
  amount: Money | null;
  amountField: React.ReactNode;
  keys: ReturnType<typeof useIdempotencyKey>;
  onBusy: (busy: boolean) => void;
  // Something changed on the server: the wallet should read itself again.
  onChanged: () => void;
  onClose: () => void;
}) {
  const usable = bank.accounts.filter((account) => !account.blocked);
  const [picked, setPicked] = useState<string | null>(null);
  const [linking, setLinking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [topup, setTopup] = useState<BankTopup | null>(null);
  const account = usable.find((a) => a.id === picked) ?? usable[0];

  const changed = useRef(onChanged);
  useEffect(() => {
    changed.current = onChanged;
  }, [onChanged]);

  // The bank payment is accepted within seconds; the money itself takes days.
  const waitingFor = topup && topup.status === "PENDING" && !topup.arrivesOn ? topup.id : null;
  useEffect(() => {
    if (!waitingFor) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const poll = async () => {
      try {
        const { topup: now } = await graphql<BankTopupData, { id: string }>(BANK_TOPUP_QUERY, { id: waitingFor });
        if (stopped) return;
        if (now?.status === "FAILED") {
          setTopup(null);
          return setError(`Your bank did not accept the payment and nothing was taken. ${now.paymentAttempt.failureMessage ?? ""}`.trim());
        }
        if (now && (now.arrivesOn || now.status !== "PENDING")) {
          setTopup(now);
          return changed.current();
        }
      } catch {
        // Keep asking: a failed read says nothing about the top-up.
      }
      if (!stopped) timer = setTimeout(poll, POLL_MS);
    };
    timer = setTimeout(poll, POLL_MS);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [waitingFor]);

  if (topup?.arrivesOn) return <OnItsWay topup={topup} onClose={onClose} />;

  if (!account || linking) {
    return (
      <LinkBankForm
        onBusy={onBusy}
        onLinked={(id) => {
          setPicked(id);
          setLinking(false);
          onChanged();
        }}
      />
    );
  }

  const working = busy || waitingFor !== null;

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!amount) return setError("Enter an amount more than zero, like 25 or 25.50.");
    if (BigInt(amount.amountMinor) < LEAST_MINOR) return setError("Bank top-ups start at $1.00.");
    if (BigInt(amount.amountMinor) > LIMIT_MINOR) return setError("Top-ups are limited to $10,000.00 at a time.");
    setBusy(true);
    onBusy(true);
    setError(null);
    try {
      const { topUpFromBank } = await graphql<TopUpFromBankData, TopUpFromBankVariables>(TOP_UP_FROM_BANK_MUTATION, {
        input: {
          bankAccountId: account.id,
          amountMinor: amount.amountMinor,
          idempotencyKey: keys.keyFor(`bank:${account.id}:${amount.amountMinor}`),
        },
      });
      const [refusal] = topUpFromBank.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !topUpFromBank.topup) return setError(refusal?.message ?? "The top-up did not start.");
      setTopup(topUpFromBank.topup);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
      onBusy(false);
    }
  }

  return (
    <form onSubmit={submit} noValidate className="grid gap-4">
      {amountField}
      <div className="space-y-2" role="radiogroup" aria-label="Bank account">
        {usable.map((a) => (
          <ChoiceRow
            key={a.id}
            checked={a.id === account.id}
            disabled={working}
            onSelect={() => setPicked(a.id)}
            label={`${a.bankName} ending ${a.last4}`}
          >
            <BankMark />
            <span className="min-w-0 flex-1 truncate text-sm font-medium">
              {a.bankName} •••• {a.last4}
            </span>
          </ChoiceRow>
        ))}
        <Button type="button" variant="ghost" size="sm" disabled={working} onClick={() => setLinking(true)}>
          <Plus /> Another bank
        </Button>
      </div>
      {amount && <WhatHappens amount={amount} account={account} arrivesOn={bank.arrivesOn} />}
      {error && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertDescription>{error}</AlertDescription>
        </Alert>
      )}
      <Button type="submit" size="lg" className="w-full" disabled={working}>
        {working && <Loader2 className="animate-spin" />}
        {working ? "Asking your bank" : amount ? `Top up ${formatMoney(amount)}` : "Top up"}
      </Button>
    </form>
  );
}

const Line = ({ what, when, note }: { what: string; when: string; note?: string }) => (
  <div className="flex items-baseline justify-between gap-4 py-3">
    <dt className="min-w-0">
      <span className="block text-sm font-medium">{when}</span>
      {note && <span className="text-muted-foreground block text-sm text-pretty">{note}</span>}
    </dt>
    <dd className="tabular shrink-0 text-sm font-semibold">{what}</dd>
  </div>
);

function WhatHappens({ amount, account, arrivesOn }: { amount: Money; account: BankAccount; arrivesOn: string }) {
  const { now, later } = split(amount, account.instantLeft);
  const { state } = useBuyerIdentity();
  const unverified = state.kind === "ready" && state.identity.tier !== "VERIFIED";
  return (
    <div>
      <dl className="bg-foreground/4 divide-y rounded-2xl px-4" data-testid="bank-split">
        {!isZero(now) && <Line what={formatMoney(now)} when="Right away" note="To pay shops" />}
        {!isZero(later) && <Line what={formatMoney(later)} when={dayInWords(arrivesOn)} note={isZero(now) ? "Your bank takes a few days" : "To pay shops or send to people"} />}
        {isZero(later) && <Line what={formatMoney(now)} when={dayInWords(arrivesOn)} note="You can send it to people too" />}
      </dl>
      {unverified && isZero(now) && (
        <p className="text-muted-foreground mt-2 px-1 text-sm">
          <Link href="/wallet/verify" className="text-foreground font-medium underline underline-offset-4">
            Verify your identity
          </Link>{" "}
          to use up to $100.00 right away.
        </p>
      )}
    </div>
  );
}

function OnItsWay({ topup, onClose }: { topup: BankTopup; onClose: () => void }) {
  const day = dayInWords(topup.arrivesOn ?? "");
  const all = topup.usableNow.amountMinor === topup.amount.amountMinor;
  return (
    <div className="flex flex-col items-center gap-2 pt-2 text-center" role="status" data-testid="bank-on-its-way">
      <ArtIcon name="bank" className="size-28" />
      <p className="font-display mt-2 text-2xl">{formatMoney(topup.amount)} is on its way</p>
      <p className="text-muted-foreground max-w-xs text-sm text-pretty">
        {isZero(topup.usableNow)
          ? `It should be in your balance by ${day}. We email you if your bank says no.`
          : all
            ? `You can pay shops with all of it now. From ${day} you can also send it to people.`
            : `You can pay shops with ${formatMoney(topup.usableNow)} of it now. The rest should be there by ${day}.`}
      </p>
      <Button size="lg" className="mt-4 w-full" onClick={onClose}>
        Done
      </Button>
    </div>
  );
}
