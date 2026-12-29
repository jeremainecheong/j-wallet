"use client";

import { AlertCircle, Loader2 } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { ProfileForm } from "@/components/identity/ProfileForm";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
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
import type { BankFunding } from "@/graphql/bank";
import type { UserError } from "@/graphql/checkout";
import {
  ADD_TEST_FUNDS_MUTATION,
  SEND_MONEY_MUTATION,
  type AddTestFundsData,
  type SendMoneyData,
  type Wallet,
  type WalletMove,
} from "@/graphql/wallet";
import { sendable } from "@/lib/bank";
import { graphql } from "@/lib/graphql";
import { personLabel } from "@/lib/insights";
import { formatMoney, parseMoney } from "@/lib/money";
import { cn } from "@/lib/utils";
import { CopyField } from "./parts";
import { useIdempotencyKey } from "./useIdempotencyKey";

type SheetProps = { open: boolean; onOpenChange: (open: boolean) => void };
type MoveProps = SheetProps & { wallet: Wallet; onDone: (wallet: Wallet) => void };

const PRESETS = ["10", "50", "100"];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// Runs a wallet mutation with the shared rules: a definite answer settles the
// key; an unknown outcome keeps it so "Try again" cannot move money twice.
function useWalletMove() {
  const keys = useIdempotencyKey();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function run<T>(fingerprint: string, call: (key: string) => Promise<{ errors: UserError[]; wallet: Wallet | null } & T>) {
    setBusy(true);
    setError(null);
    try {
      const result = await call(keys.keyFor(fingerprint));
      const [refusal] = result.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !result.wallet) {
        setError(refusal?.message ?? "That did not go through.");
        return null;
      }
      return result;
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
      return null;
    } finally {
      setBusy(false);
    }
  }

  return { busy, error, setError, run };
}

export function AddFundsDialog({ wallet, onDone, open, onOpenChange }: MoveProps) {
  const [amount, setAmount] = useState("50");
  const move = useWalletMove();
  const parsed = parseMoney(amount, wallet.currency);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!parsed) return move.setError("Enter an amount more than zero, like 25 or 25.50.");
    const result = await move.run(`fund:${parsed.amountMinor}`, async (idempotencyKey) => {
      const input: WalletMove = { ...parsed, idempotencyKey };
      return (await graphql<AddTestFundsData, { input: WalletMove }>(ADD_TEST_FUNDS_MUTATION, { input })).addTestFunds;
    });
    if (!result?.wallet) return;
    onDone(result.wallet);
    toast.success(`Added ${formatMoney(parsed)} of test money`);
    onOpenChange(false);
  }

  return (
    <Dialog open={open} onOpenChange={(next) => !move.busy && onOpenChange(next)}>
      <DialogContent className="sm:max-w-sm">
        <form onSubmit={submit} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle>Add test funds</DialogTitle>
            <DialogDescription>Sandbox money from the platform&apos;s test account. Up to $10,000 at a time.</DialogDescription>
          </DialogHeader>
          <AmountField id="fund-amount" value={amount} onChange={setAmount} currency={wallet.currency} />
          <div className="flex gap-2">
            {PRESETS.map((preset) => (
              <Button key={preset} type="button" variant="outline" size="sm" className="flex-1" onClick={() => setAmount(preset)}>
                {formatMoney({ amountMinor: `${preset}00`, currency: wallet.currency })}
              </Button>
            ))}
          </div>
          <MoveError message={move.error} />
          <DialogFooter>
            <Button type="submit" disabled={move.busy} size="lg" className="w-full">
              {move.busy && <Loader2 className="animate-spin" />}
              {parsed ? `Add ${formatMoney(parsed)}` : "Add funds"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function SendMoneyDialog({
  buyerId,
  email,
  wallet,
  bank,
  onDone,
  to,
  onTo,
  people,
  open,
  onOpenChange,
}: MoveProps & {
  buyerId: string;
  // The signed-in buyer's email, so Send can refuse their own address.
  email: string | null;
  bank: BankFunding | null;
  to: string;
  onTo: (to: string) => void;
  people: string[];
}) {
  const [amount, setAmount] = useState("");
  const move = useWalletMove();
  const parsed = parseMoney(amount, wallet.currency);
  // Money the bank has yet to pay is for shops, not people.
  const can = sendable(wallet.available, bank);
  const waiting = can.amountMinor !== wallet.available.amountMinor;
  const recipient = to.trim().toLowerCase();
  const { state: identity, replace } = useBuyerIdentity();
  // Sending needs a name on file. Ask for it here, before anything is typed, instead of refusing at the end.
  const needsName = identity.kind === "ready" && identity.identity.nextAction === "SUBMIT_PROFILE";

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    const byEmail = recipient.includes("@");
    if (byEmail ? !EMAIL.test(recipient) : !UUID.test(recipient)) {
      return move.setError("Enter the email they sign in with, or their buyer id from Receive in their wallet.");
    }
    if (recipient === buyerId.toLowerCase() || (email && recipient === email.toLowerCase())) {
      return move.setError("That is your own wallet.");
    }
    if (!parsed) return move.setError("Enter an amount more than zero, like 25 or 25.50.");
    if (BigInt(parsed.amountMinor) > BigInt(can.amountMinor)) return move.setError(`You can send up to ${formatMoney(can)}.`);
    const result = await move.run(`send:${recipient}:${parsed.amountMinor}`, async (idempotencyKey) => {
      const input = { ...parsed, idempotencyKey, ...(byEmail ? { toEmail: recipient } : { toBuyerId: recipient }) };
      return (await graphql<SendMoneyData, { input: typeof input }>(SEND_MONEY_MUTATION, { input })).sendMoney;
    });
    if (!result?.wallet) return;
    onDone(result.wallet);
    toast.success(`Sent ${formatMoney(parsed)} to ${to.trim()}`);
    onOpenChange(false);
    setAmount("");
  }

  return (
    <Dialog open={open} onOpenChange={(next) => !move.busy && onOpenChange(next)}>
      <DialogContent className="sm:max-w-md">
        {needsName ? (
          <div className="grid gap-4">
            <DialogHeader>
              <DialogTitle>Who is it from?</DialogTitle>
              <DialogDescription>Add your name once and you can send money to anyone with a jwallet.</DialogDescription>
            </DialogHeader>
            <ProfileForm profile={null} submitLabel="Continue" onSaved={replace} />
          </div>
        ) : (
          <form onSubmit={submit} noValidate className="grid gap-4">
            <DialogHeader>
              <DialogTitle>Send money</DialogTitle>
              <DialogDescription>
                {waiting
                  ? `You can send ${formatMoney(can)} now. The rest of your balance is waiting for your bank.`
                  : `Moves money between jwallet balances instantly. You have ${formatMoney(wallet.available)}.`}
              </DialogDescription>
            </DialogHeader>
            <div className="grid gap-2">
              <Label htmlFor="send-to">To</Label>
              <Input
                id="send-to"
                type="text"
                inputMode="email"
                value={to}
                onChange={(event) => onTo(event.target.value)}
                placeholder="friend@example.com"
                autoComplete="off"
                autoCapitalize="none"
                spellCheck={false}
              />
              {people.length > 0 ? (
                <div className="flex flex-wrap gap-2 pt-1" role="group" aria-label="Recent people">
                  {people.map((person) => (
                    <button
                      key={person}
                      type="button"
                      aria-pressed={recipient === person}
                      onClick={() => onTo(person)}
                      className={cn(
                        "pressable focus-visible:ring-ring/50 flex h-9 items-center gap-2 rounded-full pr-3.5 pl-1 text-sm font-medium outline-none focus-visible:ring-[3px]",
                        recipient === person ? "bg-foreground text-background" : "bg-foreground/6 hover:bg-foreground/10",
                      )}
                    >
                      <Coin name={person} className="size-7 text-xs" />
                      {personLabel(person, people)}
                    </button>
                  ))}
                </div>
              ) : (
                <p className="text-muted-foreground text-xs">Their sign-in email, or a buyer id for a guest wallet.</p>
              )}
            </div>
            <AmountField id="send-amount" value={amount} onChange={setAmount} currency={wallet.currency} />
            <MoveError message={move.error} />
            <DialogFooter>
              <Button type="submit" disabled={move.busy} size="lg" className="w-full">
                {move.busy && <Loader2 className="animate-spin" />}
                {parsed ? `Send ${formatMoney(parsed)}` : "Send"}
              </Button>
            </DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

// The amount is the point of the sheet, so it is set like one.
export function AmountField({
  id,
  value,
  onChange,
  currency,
  disabled,
}: {
  id: string;
  value: string;
  onChange: (v: string) => void;
  currency: string;
  disabled?: boolean;
}) {
  return (
    <div className="bg-foreground/4 focus-within:ring-ring/50 rounded-3xl px-5 pt-4 pb-3 transition-shadow focus-within:ring-[3px]">
      <Label htmlFor={id} className="text-muted-foreground justify-center font-normal">
        Amount ({currency})
      </Label>
      <input
        id={id}
        inputMode="decimal"
        value={value}
        onChange={(event) => onChange(event.target.value)}
        placeholder="0.00"
        autoComplete="off"
        disabled={disabled}
        className="tabular placeholder:text-foreground/25 w-full bg-transparent text-center text-[2.9rem] big-text:text-[13vw] leading-tight font-semibold tracking-tight outline-none"
      />
    </div>
  );
}

function MoveError({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertDescription>{message}</AlertDescription>
    </Alert>
  );
}

export function ReceiveDialog({ buyerId, email, open, onOpenChange }: SheetProps & { buyerId: string; email: string | null }) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Receive money</DialogTitle>
          <DialogDescription>
            {email
              ? "Share your email. Anyone with a jwallet can send you money with it."
              : "Share your buyer id. Sign in with your email and people can send to that instead."}
          </DialogDescription>
        </DialogHeader>
        <Coin name={email ?? "Guest"} className="mx-auto my-3 size-32 text-5xl" />
        {email && <CopyField value={email} what="Email" testId="receive-email" />}
        <CopyField value={buyerId} what="Buyer id" />
      </DialogContent>
    </Dialog>
  );
}
