"use client";

import { Loader2, Plus, X } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { ProfileForm } from "@/components/identity/ProfileForm";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { REQUEST_MONEY_MUTATION, type MoneyAsk, type RequestMoneyData, type RequestMoneyInput } from "@/graphql/requests";
import { graphql } from "@/lib/graphql";
import { personLabel } from "@/lib/insights";
import { formatMoney, parseMoney } from "@/lib/money";
import { splitEvenly, sum, takeEmails } from "@/lib/split";
import { cn } from "@/lib/utils";
import { AmountField, MoveError } from "./parts";
import { useWalletMove } from "./useWalletMove";

const MAX_PEOPLE = 20;
const MAX_NOTE = 80;
const ZERO = BigInt(0);

// What the sheet opens with: nothing, a shop payment to split, or a request to send again.
export type RequestDraft = { amount?: string; people?: string[]; note?: string; order?: { id: string; shop: string } };

type Props = {
  email: string | null;
  currency: string;
  draft: RequestDraft;
  // People the buyer paid before, one tap away.
  people: string[];
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onAsked: (ask: MoneyAsk) => void;
};

// Ask one person for an amount, or several for their shares. The parent gives each draft its own key.
export function RequestDialog({ email, currency, draft, people, open, onOpenChange, onAsked }: Props) {
  const [amount, setAmount] = useState(draft.amount ?? "");
  const [chosen, setChosen] = useState<string[]>(draft.people ?? []);
  const [typed, setTyped] = useState("");
  const [note, setNote] = useState(draft.note ?? "");
  // null until the buyer says: a bill with several people usually includes them, a favour from one person does not.
  const [mine, setMine] = useState<boolean | null>(null);
  // What was typed per person; null means everyone pays the same.
  const [custom, setCustom] = useState<Record<string, string> | null>(null);
  const move = useWalletMove();
  const { state: identity, replace } = useBuyerIdentity();
  const needsName = identity.kind === "ready" && identity.identity.nextAction === "SUBMIT_PROFILE";

  const total = parseMoney(amount, currency);
  const withMe = mine ?? (draft.order !== undefined || chosen.length > 1);
  const totalMinor = total ? BigInt(total.amountMinor) : ZERO;
  const even = splitEvenly(totalMinor, chosen.length, withMe);
  const shares = custom ? chosen.map((who) => BigInt(parseMoney(custom[who] ?? "", currency)?.amountMinor ?? "0")) : even.shares;
  const asked = sum(shares);
  const left = totalMinor - asked;
  const own = withMe ? left : ZERO;
  const money = (minor: bigint) => formatMoney({ amountMinor: minor.toString(), currency });
  const suggestions = people.filter((person) => !chosen.includes(person) && person !== email);

  function add(text: string): string[] {
    const { emails, rest } = takeEmails(text);
    const self = emails.includes(email ?? "");
    const next = [...new Set([...chosen, ...emails.filter((it) => it !== email)])].slice(0, MAX_PEOPLE);
    setChosen(next);
    setTyped(rest);
    if (self) move.setError("Your own share is already part of the split. Add the other people.");
    else move.setError(null);
    return next;
  }

  function remove(who: string) {
    setChosen(chosen.filter((it) => it !== who));
  }

  function toggleCustom(on: boolean) {
    // Start from the even split, so only what differs needs typing.
    setCustom(on ? Object.fromEntries(chosen.map((who, i) => [who, plain(even.shares[i], currency)])) : null);
  }

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (typed.trim()) {
      // An address still in the box joins the others, and the new split is shown before anything is sent.
      if (add(typed).length === chosen.length) move.setError(`${typed.trim()} is not someone you can add.`);
      return;
    }
    if (!total) return move.setError("Enter an amount more than zero, like 25 or 25.50.");
    if (chosen.length === 0) return move.setError("Add the email of at least one person.");
    if (shares.some((share) => share <= ZERO)) return move.setError("Everyone you ask needs a share of more than zero.");
    if (left < ZERO) return move.setError(`The shares come to ${money(-left)} more than the total.`);
    if (!withMe && left > ZERO) return move.setError(`${money(left)} still has to go to someone.`);

    const input = {
      totalMinor: total.amountMinor,
      currency,
      ownShareMinor: own.toString(),
      shares: chosen.map((who, i) => ({ email: who, amountMinor: shares[i].toString() })),
      note: note.trim(),
      ...(draft.order && { orderId: draft.order.id }),
    };
    const result = await move.run(JSON.stringify(input), async (idempotencyKey) => {
      const variables = { input: { ...input, idempotencyKey } };
      return (await graphql<RequestMoneyData, { input: RequestMoneyInput }>(REQUEST_MONEY_MUTATION, variables)).requestMoney;
    });
    if (!result?.ask) return;
    onOpenChange(false);
    toast.success(`Asked ${chosen.length === 1 ? personLabel(chosen[0], []) : `${chosen.length} people`} for ${money(asked)}`);
    onAsked(result.ask);
  }

  return (
    <Dialog open={open} onOpenChange={(next) => !move.busy && onOpenChange(next)}>
      <DialogContent className="sm:max-w-md">
        {!email ? (
          <DialogHeader>
            <DialogTitle>Request money</DialogTitle>
            <DialogDescription>
              Sign in with your email first, so people can see who is asking. This is a guest wallet.
            </DialogDescription>
          </DialogHeader>
        ) : needsName ? (
          <div className="grid gap-4">
            <DialogHeader>
              <DialogTitle>Who is asking?</DialogTitle>
              <DialogDescription>Add your name once and you can ask anyone for money.</DialogDescription>
            </DialogHeader>
            <ProfileForm profile={null} submitLabel="Continue" onSaved={replace} />
          </div>
        ) : (
          <form onSubmit={submit} noValidate className="grid grid-cols-1 gap-4">
            <DialogHeader>
              <DialogTitle>{draft.order ? `Split ${draft.order.shop}` : "Request money"}</DialogTitle>
              <DialogDescription>
                They get an email and pay in one tap. They do not need a jwallet yet.
              </DialogDescription>
            </DialogHeader>
            <AmountField id="request-amount" value={amount} onChange={setAmount} currency={currency} />
            <div className="grid grid-cols-1 gap-2">
              <Label htmlFor="request-people">From</Label>
              <div className="relative">
                <Input
                  id="request-people"
                  type="text"
                  inputMode="email"
                  value={typed}
                  onChange={(event) => {
                    const text = event.target.value;
                    // A comma, a space or a pasted list adds people as it goes.
                    if (/[\s,;]/.test(text) && takeEmails(text).emails.length > 0) add(text);
                    else setTyped(text);
                  }}
                  onBlur={() => takeEmails(typed).emails.length > 0 && add(typed)}
                  placeholder={chosen.length ? "Add someone else" : "friend@example.com"}
                  autoComplete="off"
                  autoCapitalize="none"
                  spellCheck={false}
                  className="pr-12"
                />
                {typed && (
                  <Button type="button" variant="ghost" size="icon" aria-label="Add person" className="absolute top-1/2 right-1 -translate-y-1/2" onClick={() => add(typed)}>
                    <Plus />
                  </Button>
                )}
              </div>
              {suggestions.length > 0 && chosen.length < MAX_PEOPLE && (
                <div className="flex flex-wrap gap-2 pt-1" role="group" aria-label="Recent people">
                  {suggestions.map((person) => (
                    <button
                      key={person}
                      type="button"
                      onClick={() => setChosen([...chosen, person])}
                      className="pressable focus-visible:ring-ring/50 bg-foreground/6 hover:bg-foreground/10 flex h-9 items-center gap-2 rounded-full pr-3.5 pl-1 text-sm font-medium outline-none focus-visible:ring-[3px]"
                    >
                      <Coin name={person} className="size-7 text-xs" />
                      {personLabel(person, people)}
                    </button>
                  ))}
                </div>
              )}
            </div>
            {chosen.length > 0 && (
              <div className="grid grid-cols-1 gap-2">
                {(chosen.length > 1 || withMe) && (
                  <div className="bg-foreground/6 grid grid-cols-2 rounded-full p-1 text-sm font-medium" role="group" aria-label="How to split">
                    {[false, true].map((on) => (
                      <button
                        key={String(on)}
                        type="button"
                        aria-pressed={(custom !== null) === on}
                        onClick={() => toggleCustom(on)}
                        className={cn(
                          "focus-visible:ring-ring/50 h-9 rounded-full outline-none focus-visible:ring-[3px]",
                          (custom !== null) === on ? "bg-card shadow-sm dark:bg-foreground/15" : "text-muted-foreground",
                        )}
                      >
                        {on ? "Custom" : "Evenly"}
                      </button>
                    ))}
                  </div>
                )}
                <ul className="divide-y" data-testid="request-shares">
                  {chosen.map((who, i) => (
                    <li key={who} className="flex min-h-14 items-center gap-3 py-2">
                      <Coin name={who} className="size-9 text-sm" />
                      <span className="min-w-0 flex-1 truncate text-sm font-medium" title={who}>
                        {who}
                      </span>
                      {custom ? (
                        <Input
                          inputMode="decimal"
                          aria-label={`Amount from ${who}`}
                          value={custom[who] ?? ""}
                          onChange={(event) => setCustom({ ...custom, [who]: event.target.value })}
                          placeholder="0.00"
                          autoComplete="off"
                          className="tabular h-10 w-24 text-right"
                        />
                      ) : (
                        <span className="tabular text-sm font-semibold">{total ? money(shares[i]) : ""}</span>
                      )}
                      <Button type="button" variant="ghost" size="icon" className="text-muted-foreground -mr-2" aria-label={`Remove ${who}`} onClick={() => remove(who)}>
                        <X />
                      </Button>
                    </li>
                  ))}
                  <li className="flex min-h-14 items-center gap-3 py-2">
                    <label htmlFor="request-mine" className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 text-sm font-medium">
                      <Coin name={email} className={cn("size-9 text-sm transition-opacity", !withMe && "opacity-40")} />
                      <span className={withMe ? undefined : "text-muted-foreground"}>I pay a share too</span>
                    </label>
                    {withMe && total && (
                      <span className={cn("tabular text-sm font-semibold", own < ZERO && "text-destructive")} data-testid="own-share">
                        {money(own)}
                      </span>
                    )}
                    <Switch id="request-mine" checked={withMe} onCheckedChange={setMine} />
                  </li>
                </ul>
                {custom && !withMe && total && left !== ZERO && (
                  <p className="text-muted-foreground text-sm" role="status">
                    {left > ZERO ? `${money(left)} left to give out.` : `${money(-left)} more than the total.`}
                  </p>
                )}
              </div>
            )}
            <div className="grid grid-cols-1 gap-2">
              <Label htmlFor="request-note">What for</Label>
              <Input id="request-note" value={note} onChange={(event) => setNote(event.target.value)} maxLength={MAX_NOTE} placeholder="Dinner on Friday" autoComplete="off" />
            </div>
            <MoveError message={move.error} />
            <DialogFooter>
              <Button type="submit" disabled={move.busy} size="lg" className="w-full">
                {move.busy && <Loader2 className="animate-spin" />}
                {total && chosen.length > 0 && asked > ZERO ? `Ask for ${money(asked)}` : "Ask"}
              </Button>
            </DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

// "33.34": an amount as it is typed.
function plain(minor: bigint, currency: string): string {
  return minor > ZERO ? formatMoney({ amountMinor: minor.toString(), currency }).replace(/[^\d.]/g, "") : "";
}
