"use client";

// The sheets that change a pot: open or edit one, move money, close it, and set round-ups.
import { Loader2 } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { PotCoin } from "@/components/savings/PotCoin";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  CLOSE_POT_MUTATION,
  CREATE_POT_MUTATION,
  MOVE_POT_MONEY_MUTATION,
  SET_ROUND_UPS_MUTATION,
  TURN_OFF_ROUND_UPS_MUTATION,
  UPDATE_POT_MUTATION,
  type AnswerData,
  type Pot,
  type PotTerms,
  type Savings,
} from "@/graphql/savings";
import { CREATE_SCHEDULE_MUTATION, type ScheduleAnswer, type SchedulePlan } from "@/graphql/schedules";
import type { Wallet } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { covers, formatMoney, parseMoney, type Money } from "@/lib/money";
import { toGo, weekly } from "@/lib/savings";
import { isoDay } from "@/lib/schedules";
import { cn } from "@/lib/utils";
import { AmountField, MoveError } from "./parts";
import { useWalletMove } from "./useWalletMove";
import { NOW, WhenField, badDate, timeZone, type When } from "./WhenField";

type Done = (wallet: Wallet) => void;

const plain = (money: Money) => formatMoney(money).replace(/[^\d.]/g, "").replace(/\.00$/, "");
const BAD_AMOUNT = "Enter an amount more than zero, like 25 or 25.50.";

// Without a pot it opens a new one, otherwise it changes that one. place: where it stands among the others, which gives it its colour.
export function PotDialog({ pot, place, wallet, onClose, onDone }: { pot?: Pot; place: number; wallet: Wallet; onClose: () => void; onDone: (wallet: Wallet, id?: string) => void }) {
  const [name, setName] = useState(pot?.name ?? "");
  const [goal, setGoal] = useState(pot?.goal ? plain(pot.goal) : "");
  const [by, setBy] = useState(pot?.targetOn ?? "");
  const [first, setFirst] = useState("");
  const [today] = useState(() => new Date());
  const move = useWalletMove();
  const { currency } = wallet;
  const target = parseMoney(goal, currency);
  const start = parseMoney(first, currency);
  const preview = { name, balance: pot?.balance ?? start ?? { amountMinor: "0", currency }, goal: target, targetOn: by || null };
  const each = weekly(preview, today);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!name.trim()) return move.setError("Give your pot a name.");
    if (goal.trim() && !target) return move.setError(BAD_AMOUNT);
    if (first.trim() && !start) return move.setError(BAD_AMOUNT);
    if (start && !covers(wallet.available, start)) return move.setError(`You have ${formatMoney(wallet.available)} to set aside.`);
    const terms: PotTerms = { name: name.trim(), ...(target && { goalMinor: target.amountMinor }), ...(target && by && { targetOn: by }) };
    const result = await move.run(`pot:${pot?.id}:${JSON.stringify(terms)}:${start?.amountMinor}`, async (idempotencyKey) => {
      if (pot) return (await graphql<AnswerData<{ pot: { id: string } | null }>, { input: PotTerms & { id: string } }>(UPDATE_POT_MUTATION, { input: { id: pot.id, ...terms } })).answer;
      const input = { ...terms, idempotencyKey, ...(start && { firstMinor: start.amountMinor }) };
      return (await graphql<AnswerData<{ pot: { id: string } | null }>, { input: typeof input }>(CREATE_POT_MUTATION, { input })).answer;
    });
    if (!result?.wallet) return;
    toast.success(pot ? "Saved" : `${terms.name} is open`);
    onClose();
    onDone(result.wallet, result.pot?.id);
  }

  const amount = (id: string, label: string, value: string, change: (value: string) => void) => (
    <div className="grid gap-2">
      <Label htmlFor={id}>{label}</Label>
      <div className="relative">
        <span className="text-muted-foreground pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-sm">$</span>
        <Input id={id} inputMode="decimal" autoComplete="off" value={value} onChange={(e) => change(e.target.value)} className="tabular pl-7" />
      </div>
    </div>
  );

  return (
    <Dialog open onOpenChange={(next) => !next && !move.busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <form onSubmit={submit} noValidate className="grid gap-4">
          <DialogHeader className="items-center text-center sm:text-center">
            <PotCoin pot={preview} place={place} className="mb-1 size-20 text-3xl" />
            <DialogTitle>{pot ? "Change this pot" : "New pot"}</DialogTitle>
            <DialogDescription>{pot ? "The money in it stays where it is." : "Only the name is needed. The rest can wait."}</DialogDescription>
          </DialogHeader>
          <div className="grid gap-2">
            <Label htmlFor="pot-name">What is it for?</Label>
            <Input id="pot-name" value={name} maxLength={40} autoComplete="off" placeholder="Trip to Lisbon" onChange={(e) => setName(e.target.value)} />
          </div>
          <div className="grid grid-cols-2 gap-3 big-text:grid-cols-1">
            {amount("pot-goal", "Goal (optional)", goal, setGoal)}
            <div className="grid gap-2">
              <Label htmlFor="pot-by">By (optional)</Label>
              <Input id="pot-by" type="date" value={by} min={isoDay(today)} disabled={!target} onChange={(e) => setBy(e.target.value)} />
            </div>
          </div>
          {!pot && amount("pot-first", "Put in now (optional)", first, setFirst)}
          {each && <p className="text-muted-foreground text-sm">That is {formatMoney(each)} a week.</p>}
          <MoveError message={move.error} />
          <DialogFooter>
            <Button type="submit" size="lg" className="w-full" disabled={move.busy}>
              {move.busy && <Loader2 className="animate-spin" />}
              {pot ? "Save" : "Open pot"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function MovePotDialog({ pot, wallet, out, onClose, onDone }: { pot: Pot; wallet: Wallet; out: boolean; onClose: () => void; onDone: Done }) {
  const [amount, setAmount] = useState("");
  const [today] = useState(() => new Date());
  const [when, setWhen] = useState<When>(NOW);
  const move = useWalletMove();
  const parsed = parseMoney(amount, wallet.currency);
  const source = out ? pot.balance : wallet.available;
  const left = toGo(pot);
  const each = weekly(pot, today);
  // Shortcuts: a week's worth and the rest of the goal going in, everything coming out.
  const picks = out
    ? [{ label: "All of it", money: pot.balance }]
    : [each && { label: "A week's worth", money: each }, left && { label: "The rest", money: left }].filter((pick) => !!pick);
  const usable = picks.filter(({ money }) => money.amountMinor !== "0" && covers(source, money));

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!parsed) return move.setError(BAD_AMOUNT);
    if (when.every !== "NOW") return plan(parsed.amountMinor);
    if (!covers(source, parsed)) return move.setError(out ? `${pot.name} holds ${formatMoney(source)}.` : `You have ${formatMoney(source)} to set aside.`);
    const result = await move.run(`${out}:${pot.id}:${parsed.amountMinor}`, async (idempotencyKey) => {
      const input = { id: pot.id, amountMinor: parsed.amountMinor, out, idempotencyKey };
      return (await graphql<AnswerData, { input: typeof input }>(MOVE_POT_MONEY_MUTATION, { input })).answer;
    });
    if (!result?.wallet) return;
    toast.success(out ? `${formatMoney(parsed)} is back in your balance` : `${formatMoney(parsed)} set aside for ${pot.name}`);
    onClose();
    onDone(result.wallet);
  }

  async function plan(amountMinor: string) {
    const wrong = badDate(when);
    if (wrong || when.every === "NOW") return move.setError(wrong);
    const terms: SchedulePlan = { amountMinor, every: when.every, firstOn: when.on, timeZone: timeZone(), potId: pot.id };
    const result = await move.run(`plan:${JSON.stringify(terms)}`, async (idempotencyKey) => {
      const input = { ...terms, idempotencyKey };
      return (await graphql<ScheduleAnswer, { input: typeof input }>(CREATE_SCHEDULE_MUTATION, { input })).answer;
    });
    if (!result) return;
    toast.success("Planned");
    onClose();
    onDone(wallet);
  }

  return (
    <Dialog open onOpenChange={(next) => !next && !move.busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <form onSubmit={submit} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle>{out ? `Take from ${pot.name}` : `Add to ${pot.name}`}</DialogTitle>
            <DialogDescription>{out ? `It holds ${formatMoney(source)}.` : `You have ${formatMoney(source)} to set aside.`}</DialogDescription>
          </DialogHeader>
          <AmountField id="pot-amount" value={amount} onChange={setAmount} currency={wallet.currency} />
          {usable.length > 0 && (
            <div className="flex gap-2 big-text:flex-col">
              {usable.map(({ label, money }) => (
                <Button key={label} type="button" variant="outline" size="sm" className="flex-1" onClick={() => setAmount(plain(money))}>
                  {label}, {formatMoney(money)}
                </Button>
              ))}
            </div>
          )}
          {!out && <WhenField id="pot-when" value={when} onChange={setWhen} />}
          <MoveError message={move.error} />
          <DialogFooter>
            <Button type="submit" size="lg" className="w-full" disabled={move.busy}>
              {move.busy && <Loader2 className="animate-spin" />}
              {out ? "Take out" : when.every === "NOW" ? "Put in" : "Plan"} {parsed && formatMoney(parsed)}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function ClosePotDialog({ pot, onClose, onDone }: { pot: Pot; onClose: () => void; onDone: Done }) {
  const move = useWalletMove();
  const empty = pot.balance.amountMinor === "0";

  async function close() {
    const result = await move.run(`close:${pot.id}`, async (idempotencyKey) => {
      const input = { id: pot.id, idempotencyKey };
      return (await graphql<AnswerData, { input: typeof input }>(CLOSE_POT_MUTATION, { input })).answer;
    });
    if (!result?.wallet) return;
    toast.success(empty ? `${pot.name} is closed` : `${formatMoney(pot.balance)} is back in your balance`);
    onDone(result.wallet);
  }

  return (
    <Dialog open onOpenChange={(next) => !next && !move.busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Close {pot.name}?</DialogTitle>
          <DialogDescription>{empty ? "It is empty, so nothing moves." : `Its ${formatMoney(pot.balance)} goes back to your balance.`} A closed pot cannot be opened again.</DialogDescription>
        </DialogHeader>
        <MoveError message={move.error} />
        <DialogFooter>
          <Button variant="outline" size="lg" disabled={move.busy} onClick={onClose}>
            Keep it
          </Button>
          <Button size="lg" disabled={move.busy} onClick={() => void close()}>
            {move.busy && <Loader2 className="animate-spin" />} Close pot
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

const MULTIPLES = [1, 2, 5];

export function RoundUpsDialog({ savings: { pots, roundUps }, onClose, onDone }: { savings: Savings; onClose: () => void; onDone: Done }) {
  const [potId, setPotId] = useState(roundUps?.potId ?? pots[0].id);
  const [multiple, setMultiple] = useState(roundUps?.multiple ?? 1);
  const move = useWalletMove();
  const change = formatMoney({ amountMinor: String(40 * multiple), currency: pots[0].balance.currency });

  async function run(call: () => Promise<AnswerData>, done: string) {
    const result = await move.run(done, async () => (await call()).answer);
    if (!result?.wallet) return;
    toast.success(done);
    onClose();
    onDone(result.wallet);
  }

  return (
    <Dialog open onOpenChange={(next) => !next && !move.busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Round-ups</DialogTitle>
          <DialogDescription>Pay a shop $4.60 from your balance, and {change} goes to your pot. Never more than you have.</DialogDescription>
        </DialogHeader>
        <fieldset className="grid gap-2">
          <legend className="mb-2 text-sm font-medium">Save</legend>
          <div className="grid grid-cols-3 gap-2">
            {MULTIPLES.map((times) => (
              <button
                key={times}
                type="button"
                aria-pressed={multiple === times}
                onClick={() => setMultiple(times)}
                className={cn(
                  "pressable focus-visible:ring-ring/50 h-11 rounded-full px-2 text-sm font-medium outline-none focus-visible:ring-[3px]",
                  multiple === times ? "bg-primary text-primary-foreground" : "bg-primary/6 hover:bg-primary/10",
                )}
              >
                {times === 1 ? "The change" : `${times} times`}
              </button>
            ))}
          </div>
        </fieldset>
        <div className="bg-primary/4 flex items-center justify-between gap-4 rounded-2xl px-4 py-3 text-sm">
          <label htmlFor="round-ups-pot">Into</label>
          <select
            id="round-ups-pot"
            value={potId}
            onChange={(event) => setPotId(event.target.value)}
            className="select-chevron focus-visible:ring-ring/50 -mr-2 min-w-0 appearance-none rounded-lg bg-transparent py-1 pr-8 text-right font-medium text-ellipsis outline-none focus-visible:ring-[3px]"
          >
            {pots.map(({ id, name }) => (
              <option key={id} value={id}>
                {name}
              </option>
            ))}
          </select>
        </div>
        <MoveError message={move.error} />
        <DialogFooter>
          {roundUps && (
            <Button variant="outline" size="lg" disabled={move.busy} onClick={() => void run(() => graphql<AnswerData>(TURN_OFF_ROUND_UPS_MUTATION), "Round-ups are off")}>
              Turn off
            </Button>
          )}
          <Button
            size="lg"
            disabled={move.busy}
            onClick={() => void run(() => graphql<AnswerData, { input: { potId: string; multiple: number } }>(SET_ROUND_UPS_MUTATION, { input: { potId, multiple } }), roundUps ? "Saved" : "Round-ups are on")}
          >
            {move.busy && <Loader2 className="animate-spin" />} {roundUps ? "Save" : "Turn on"}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
