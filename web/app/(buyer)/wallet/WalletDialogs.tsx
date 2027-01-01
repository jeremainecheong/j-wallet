"use client";

import { Loader2 } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { ProfileForm } from "@/components/identity/ProfileForm";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { post } from "@/components/motion/post";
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
import { CREATE_SCHEDULE_MUTATION, type ScheduleAnswer, type SchedulePlan } from "@/graphql/schedules";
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
import { AmountField, CopyField, MoveError } from "./parts";
import { useWalletMove } from "./useWalletMove";
import { NOW, WhenField, badDate, timeZone, type When } from "./WhenField";

type SheetProps = { open: boolean; onOpenChange: (open: boolean) => void };
type MoveProps = SheetProps & { wallet: Wallet; onDone: (wallet: Wallet) => void };

const PRESETS = ["10", "50", "100"];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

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
  onPlanned,
  when,
  onWhen,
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
  onPlanned: () => void;
  when: When;
  onWhen: (when: When) => void;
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
    const person = byEmail ? { toEmail: recipient } : { toBuyerId: recipient };
    if (when.every !== "NOW") return plan(parsed.amountMinor, person);
    if (BigInt(parsed.amountMinor) > BigInt(can.amountMinor)) return move.setError(`You can send up to ${formatMoney(can)}.`);
    const result = await move.run(`send:${recipient}:${parsed.amountMinor}`, async (idempotencyKey) => {
      const input = { ...parsed, idempotencyKey, ...person };
      return (await graphql<SendMoneyData, { input: typeof input }>(SEND_MONEY_MUTATION, { input })).sendMoney;
    });
    if (!result?.wallet) return;
    onDone(result.wallet);
    toast.success(`Sent ${formatMoney(parsed)} to ${to.trim()}`);
    post({ slip: formatMoney(parsed), to: to.trim() });
    onOpenChange(false);
    setAmount("");
  }

  async function plan(amountMinor: string, person: Pick<SchedulePlan, "toEmail" | "toBuyerId">) {
    const wrong = badDate(when);
    if (wrong || when.every === "NOW") return move.setError(wrong);
    const terms: SchedulePlan = { amountMinor, every: when.every, firstOn: when.on, timeZone: timeZone(), note: when.note.trim(), ...person };
    const result = await move.run(`plan:${JSON.stringify(terms)}`, async (idempotencyKey) => {
      const input = { ...terms, idempotencyKey };
      return (await graphql<ScheduleAnswer, { input: typeof input }>(CREATE_SCHEDULE_MUTATION, { input })).answer;
    });
    if (!result) return;
    toast.success("Planned");
    onOpenChange(false);
    setAmount("");
    onWhen(NOW);
    onPlanned();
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
              <DialogTitle>{when.every === "NOW" ? "Send money" : "Plan a payment"}</DialogTitle>
              <DialogDescription>
                {when.every !== "NOW"
                  ? "It leaves by itself. The money only has to be there on the day."
                  : waiting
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
                        recipient === person ? "bg-primary text-primary-foreground" : "bg-primary/6 hover:bg-primary/10",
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
            <WhenField id="send-when" value={when} onChange={onWhen} withNote />
            <MoveError message={move.error} />
            <DialogFooter>
              <Button type="submit" disabled={move.busy} size="lg" className="w-full">
                {move.busy && <Loader2 className="animate-spin" />}
                {when.every === "NOW" ? "Send" : "Plan"} {parsed && formatMoney(parsed)}
              </Button>
            </DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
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
