"use client";

// Linked bank accounts and automatic top-ups, under the cards.
import { AlertCircle, ChevronRight, Loader2, Plus, Repeat } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { brandName } from "@/components/buyer/CardBrand";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import {
  REMOVE_BANK_MUTATION,
  SET_AUTO_TOP_UP_MUTATION,
  TURN_OFF_AUTO_TOP_UP_MUTATION,
  type AutoTopUp,
  type BankAccount,
  type RemoveBankData,
  type SetAutoTopUpData,
  type SetAutoTopUpVariables,
  type TurnOffAutoTopUpData,
} from "@/graphql/bank";
import type { SavedCard } from "@/graphql/cards";
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney, type Money } from "@/lib/money";
import { BankMark, LinkBankDialog } from "./LinkBankForm";
import { Section } from "./parts";
import type { Bank } from "./useBank";

const message = (err: unknown) => (err instanceof Error ? err.message : "Something went wrong.");
const name = (account: BankAccount) => `${account.bankName} •••• ${account.last4}`;

// Where automatic money can come from: a bank account or a saved card.
type Source = { id: string; label: string; kind: "bank" | "card" };

export function BankSection({ bank: { bank, failed }, cards, onChanged }: { bank: Bank; cards: SavedCard[]; onChanged: () => void }) {
  const [linking, setLinking] = useState(false);
  const [removing, setRemoving] = useState<BankAccount | null>(null);
  const [automatic, setAutomatic] = useState(false);
  if (failed && !bank) {
    return (
      <Section title="Bank accounts">
        <p className="surface text-muted-foreground py-5">Could not load your bank accounts. Refresh to try again.</p>
      </Section>
    );
  }
  if (!bank) return <Skeleton className="h-40 rounded-[1.25rem]" />;
  const { accounts, autoTopUp } = bank;
  const sources: Source[] = [
    ...accounts.filter((account) => !account.blocked).map((account) => ({ id: account.id, label: name(account), kind: "bank" as const })),
    ...cards.map((card) => ({ id: card.id, label: `${brandName(card.brand)} •••• ${card.last4}`, kind: "card" as const })),
  ];

  return (
    <>
      <Section title="Bank accounts">
        <div className="surface divide-y">
          {accounts.map((account) => (
            <div key={account.id} className="flex items-center gap-3.5 py-4" data-testid="bank-account">
              <BankMark />
              <span className="min-w-0 flex-1 text-sm">
                <span className="block truncate text-[0.95rem] font-medium">{name(account)}</span>
                <span className="text-muted-foreground block">
                  {account.blocked ? "Your bank refuses payments from it" : account.accountType === "savings" ? "Savings" : "Checking"}
                </span>
              </span>
              <Button variant="ghost" size="sm" aria-label={`Remove ${account.bankName} ending ${account.last4}`} onClick={() => setRemoving(account)}>
                Remove
              </Button>
            </div>
          ))}
          <button
            type="button"
            onClick={() => setLinking(true)}
            className="pressable focus-visible:ring-ring/50 flex w-full items-center gap-3.5 rounded-xl py-4 text-left outline-none focus-visible:ring-[3px]"
          >
            <span className="border-foreground/30 grid h-7 w-11 shrink-0 place-items-center rounded-[5px] border-[1.5px] border-dashed">
              <Plus className="size-4" aria-hidden />
            </span>
            <span className="min-w-0 flex-1 text-sm">
              <span className="block text-[0.95rem] font-medium">Link a bank account</span>
              {accounts.length === 0 && <span className="text-muted-foreground block">Top up for free, by hand or by itself</span>}
            </span>
          </button>
        </div>
      </Section>
      {sources.length > 0 && (
        <Section title="Automatic top-up">
          <button
            type="button"
            onClick={() => setAutomatic(true)}
            data-testid="auto-top-up"
            className="surface pressable focus-visible:ring-ring/50 flex w-full items-center gap-3.5 py-4 text-left text-sm outline-none focus-visible:ring-[3px]"
          >
            <Repeat className="size-5 shrink-0" aria-hidden />
            <span className="min-w-0 flex-1">
              <span className="block text-[0.95rem] font-medium">
                {!autoTopUp ? "Never run low" : autoTopUp.paused ? "Paused" : `${formatMoney(autoTopUp.amount)} when you have under ${formatMoney(autoTopUp.threshold)}`}
              </span>
              <span className="text-muted-foreground block text-pretty">{autoNote(autoTopUp, sources)}</span>
            </span>
            <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
          </button>
        </Section>
      )}
      <LinkBankDialog open={linking} onOpenChange={setLinking} onLinked={onChanged} />
      {removing && (
        <RemoveBank account={removing} incoming={bank.incoming.length > 0} automatic={autoTopUp?.bankAccountId === removing.id} onClose={() => setRemoving(null)} onRemoved={onChanged} />
      )}
      {automatic && <AutoTopUpDialog auto={autoTopUp} sources={sources} onClose={() => setAutomatic(false)} onChanged={onChanged} />}
    </>
  );
}

const sourceOf = (auto: AutoTopUp | null, sources: Source[]) => sources.find(({ id }) => id === (auto?.cardId ?? auto?.bankAccountId));

function autoNote(auto: AutoTopUp | null, sources: Source[]): string {
  if (!auto) return "Refill from your bank or card when your balance gets small.";
  const source = sourceOf(auto, sources);
  if (auto.cardId && (!source || auto.pausedReason === "card_removed")) return "Its card is gone. Choose another way to pay.";
  if (auto.paused && auto.pausedReason === "card_declined") return "Your card said no, so we stopped. Choose another, or turn it on again.";
  if (auto.paused) return "A payment came back, so we stopped. Turn it on again when you are ready.";
  if (auto.reachedMonthlyCap) return `Reached your limit of ${formatMoney(auto.monthlyCap)} in 30 days. It goes on by itself.`;
  return `From ${source?.label ?? "your bank"}, at most ${formatMoney(auto.monthlyCap)} in 30 days.`;
}

function RemoveBank({
  account,
  incoming,
  automatic,
  onClose,
  onRemoved,
}: {
  account: BankAccount;
  incoming: boolean;
  automatic: boolean;
  onClose: () => void;
  onRemoved: () => void;
}) {
  const [busy, setBusy] = useState(false);

  async function remove() {
    setBusy(true);
    try {
      const { removeBankAccount } = await graphql<RemoveBankData, { input: { id: string } }>(REMOVE_BANK_MUTATION, { input: { id: account.id } });
      const [refusal] = removeBankAccount.errors;
      if (refusal) return toast.error(refusal.message);
      toast.success(`Removed ${name(account)}`);
      onRemoved();
      onClose();
    } catch (err) {
      toast.error(message(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Dialog open onOpenChange={(next) => !next && !busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Remove this account?</DialogTitle>
          <DialogDescription>
            jwallet can no longer take money from {name(account)}.{automatic && " Automatic top-ups stop."}
            {incoming && " Money already on its way still arrives."}
          </DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" size="lg" onClick={onClose} disabled={busy}>
            Keep it
          </Button>
          <Button variant="destructive" size="lg" disabled={busy} onClick={() => void remove()}>
            {busy && <Loader2 className="animate-spin" />}
            Remove account
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

const typed = (money: Money) => (money.amountMinor.endsWith("00") ? money.amountMinor.slice(0, -2) : (Number(money.amountMinor) / 100).toFixed(2));

function AutoTopUpDialog({
  auto,
  sources,
  onClose,
  onChanged,
}: {
  auto: AutoTopUp | null;
  sources: Source[];
  onClose: () => void;
  onChanged: () => void;
}) {
  const [below, setBelow] = useState(auto ? typed(auto.threshold) : "20");
  const [amount, setAmount] = useState(auto ? typed(auto.amount) : "50");
  const [cap, setCap] = useState(auto ? typed(auto.monthlyCap) : "200");
  const [from, setFrom] = useState((sourceOf(auto, sources) ?? sources[0]).id);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function run(call: () => Promise<{ errors: { message: string }[] }>, done: string) {
    setBusy(true);
    setError(null);
    try {
      const [refusal] = (await call()).errors;
      if (refusal) return setError(refusal.message);
      toast.success(done);
      onChanged();
      onClose();
    } catch (err) {
      setError(message(err));
    } finally {
      setBusy(false);
    }
  }

  function save(event: React.FormEvent) {
    event.preventDefault();
    const [thresholdMinor, amountMinor, monthlyCapMinor] = [below, amount, cap].map((text) => parseMoney(text, "USD")?.amountMinor);
    if (!thresholdMinor || !amountMinor || !monthlyCapMinor) return setError("Enter amounts more than zero, like 20 or 20.50.");
    const source = sources.find(({ id }) => id === from)?.kind === "card" ? { cardId: from } : { bankAccountId: from };
    const input = { ...source, thresholdMinor, amountMinor, monthlyCapMinor };
    void run(
      async () => (await graphql<SetAutoTopUpData, SetAutoTopUpVariables>(SET_AUTO_TOP_UP_MUTATION, { input })).setAutoTopUp,
      "Automatic top-up is on",
    );
  }

  const field = (id: string, label: string, value: string, change: (value: string) => void) => (
    <div className="flex items-center justify-between gap-4 py-3">
      <Label htmlFor={id} className="font-normal">
        {label}
      </Label>
      <div className="relative w-28">
        <span className="text-muted-foreground pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-sm">$</span>
        <Input id={id} inputMode="decimal" autoComplete="off" value={value} disabled={busy} onChange={(e) => change(e.target.value)} className="tabular pl-7 text-right" />
      </div>
    </div>
  );

  return (
    <Dialog open onOpenChange={(next) => !next && !busy && onClose()}>
      <DialogContent className="sm:max-w-md">
        <form onSubmit={save} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle>Automatic top-up</DialogTitle>
            <DialogDescription>We check now and then, and add money at most once a day. We email you each time.</DialogDescription>
          </DialogHeader>
          <div className="divide-y border-y">
            {field("auto-below", "When I have less than", below, setBelow)}
            {field("auto-amount", "Add", amount, setAmount)}
            {field("auto-cap", "Never more in 30 days than", cap, setCap)}
            <div className="flex items-center justify-between gap-4 py-3 text-sm">
              <label htmlFor="auto-from">From</label>
              <select
                id="auto-from"
                value={from}
                disabled={busy}
                onChange={(event) => setFrom(event.target.value)}
                className="select-chevron focus-visible:ring-ring/50 -mr-2 min-w-0 appearance-none rounded-lg bg-transparent py-1 pr-8 text-right font-medium text-ellipsis outline-none focus-visible:ring-[3px]"
              >
                {sources.map(({ id, label }) => (
                  <option key={id} value={id}>
                    {label}
                  </option>
                ))}
              </select>
            </div>
          </div>
          <p className="text-muted-foreground text-xs text-pretty">
            By turning this on you allow jwallet to take these amounts from the bank account or card you choose, without asking each time, until you turn it off here.
          </p>
          {error && (
            <Alert variant="destructive">
              <AlertCircle />
              <AlertDescription>{error}</AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            {auto && (
              <Button
                type="button"
                variant="outline"
                size="lg"
                disabled={busy}
                onClick={() =>
                  void run(async () => (await graphql<TurnOffAutoTopUpData>(TURN_OFF_AUTO_TOP_UP_MUTATION)).turnOffAutoTopUp, "Automatic top-up is off")
                }
              >
                Turn off
              </Button>
            )}
            <Button type="submit" size="lg" disabled={busy}>
              {busy && <Loader2 className="animate-spin" />}
              {!auto ? "Turn on" : auto.paused ? "Turn on again" : "Save"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
