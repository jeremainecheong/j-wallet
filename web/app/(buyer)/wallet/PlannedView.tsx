"use client";

// Payments planned ahead: what leaves next, and a sheet to change, skip, pause or stop each.
import { ArtIcon } from "@/components/art-icons";
import { Loader2, Plus, RefreshCw } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { CHANGE_SCHEDULE_MUTATION, UPDATE_SCHEDULE_MUTATION, type Schedule, type ScheduleAnswer, type ScheduleChange } from "@/graphql/schedules";
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney } from "@/lib/money";
import { destination, leaving, nextDay, rhythm } from "@/lib/schedules";
import { cn } from "@/lib/utils";
import { AmountField, MoveError, ViewHeader } from "./parts";
import { useWalletMove } from "./useWalletMove";

type Props = { schedules: Schedule[] | null; failed: boolean; currency: string; onChanged: () => void; onNew: () => void };

export function PlannedView({ schedules, failed, currency, onChanged, onNew }: Props) {
  const [openId, setOpenId] = useState<string | null>(null);
  if (!schedules) {
    if (!failed) return <Skeleton className="h-96 rounded-3xl" />;
    return (
      <div className="surface flex flex-col items-center gap-4 px-6 py-10 text-center" role="alert">
        <p className="text-muted-foreground text-sm">Your planned payments did not load.</p>
        <Button variant="outline" onClick={onChanged}>
          <RefreshCw /> Try again
        </Button>
      </div>
    );
  }
  const open = schedules.find(({ id }) => id === openId);
  const soon = leaving(schedules, currency);
  return (
    <div className="space-y-7">
      <div className="flex items-end justify-between gap-4 pr-1 big-text:flex-wrap">
        <ViewHeader title="Planned" note={soon.amountMinor === "0" ? "Money that moves on a date you choose." : `${formatMoney(soon)} leaves in the next 30 days.`} />
        {schedules.length > 0 && (
          <Button onClick={onNew}>
            <Plus /> New
          </Button>
        )}
      </div>
      {schedules.length === 0 ? (
        <div className="surface flex flex-col items-center px-6 py-8 text-center">
          <ArtIcon name="receipt" className="mb-3 size-28" />
          <p className="font-medium">Nothing planned</p>
          <p className="text-muted-foreground mt-1 max-w-xs text-sm text-pretty">Rent on the 1st, or an allowance every Friday. Set it once and it goes by itself.</p>
          <Button className="mt-5" onClick={onNew}>
            Plan a payment
          </Button>
        </div>
      ) : (
        <ul className="grid grid-cols-1 gap-3" data-testid="planned">
          {schedules.map((schedule, i) => (
            <li key={schedule.id} className="stagger-in" style={{ "--i": i } as React.CSSProperties}>
              <PlannedRow schedule={schedule} onOpen={() => setOpenId(schedule.id)} />
            </li>
          ))}
        </ul>
      )}
      {open && <PlannedDialog key={open.id} schedule={open} onClose={() => setOpenId(null)} onChanged={onChanged} />}
    </div>
  );
}

export function PlannedRow({ schedule, onOpen }: { schedule: Schedule; onOpen: () => void }) {
  const { amount, note, every, firstOn, nextOn, paused, missedWhy } = schedule;
  const to = destination(schedule);
  return (
    <button
      type="button"
      onClick={onOpen}
      className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex w-full items-center gap-3 p-4 text-left text-sm outline-none focus-visible:ring-[3px]"
    >
      <Coin name={to} finish={schedule.potId ? "pearl" : undefined} className="size-10" />
      <span className="min-w-0 flex-1">
        <span className="flex items-baseline justify-between gap-3 big-text:flex-col">
          <span className="min-w-0 truncate font-medium">{note ?? to}</span>
          <span className={cn("tabular shrink-0 font-semibold", paused && "text-muted-foreground")}>{formatMoney(amount)}</span>
        </span>
        <span className="text-muted-foreground flex justify-between gap-3 big-text:flex-col">
          <span className="min-w-0 truncate">{note ? `To ${to}` : rhythm(every, firstOn)}</span>
          <span className="shrink-0">{paused ? "Paused" : nextOn && nextDay(nextOn)}</span>
        </span>
        {missedWhy && <span className="text-warning mt-1 block text-pretty">{missedWhy}</span>}
      </span>
    </button>
  );
}

function PlannedDialog({ schedule, onClose, onChanged }: { schedule: Schedule; onClose: () => void; onChanged: () => void }) {
  const { id, every, firstOn, nextOn, untilOn, paused, missedWhy, misses, potId } = schedule;
  const [amount, setAmount] = useState(formatMoney(schedule.amount).replace(/[^\d.]/g, ""));
  const [note, setNote] = useState(schedule.note ?? "");
  const [stopping, setStopping] = useState(false);
  const move = useWalletMove();
  const parsed = parseMoney(amount, schedule.amount.currency);
  const changed = parsed?.amountMinor !== schedule.amount.amountMinor || note.trim() !== (schedule.note ?? "");
  const to = destination(schedule);

  async function run(call: () => Promise<ScheduleAnswer>, done: string) {
    if (!(await move.run(done, async () => (await call()).answer))) return;
    toast.success(done);
    onClose();
    onChanged();
  }
  const change = (name: ScheduleChange, done: string) => {
    const input = { id, change: name, ...(name === "SKIP" && { skipOn: nextOn }) };
    return run(() => graphql<ScheduleAnswer, { input: typeof input }>(CHANGE_SCHEDULE_MUTATION, { input }), done);
  };
  async function save(event: React.FormEvent) {
    event.preventDefault();
    if (!parsed) return move.setError("Enter an amount more than zero, like 25 or 25.50.");
    const input = { id, amountMinor: parsed.amountMinor, note: note.trim() };
    await run(() => graphql<ScheduleAnswer, { input: typeof input }>(UPDATE_SCHEDULE_MUTATION, { input }), "Saved");
  }

  return (
    <Dialog open onOpenChange={(next) => !next && !move.busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <form onSubmit={save} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle className="truncate">To {to}</DialogTitle>
            <DialogDescription>
              {rhythm(every, firstOn)}
              {untilOn && ` until ${nextDay(untilOn)}`}. {paused ? "Paused." : nextOn && every !== "ONCE" && `Next: ${nextDay(nextOn).toLowerCase() === "today" ? "today" : nextDay(nextOn)}.`}
            </DialogDescription>
          </DialogHeader>
          {missedWhy && (
            <p className="bg-warning/10 rounded-2xl px-4 py-3 text-sm text-pretty">
              {missedWhy}. {paused && misses > 2 ? "It was missed three times, so we paused it." : nextOn && nextDay(nextOn) === "Today" ? "We keep trying until tomorrow." : "That date was missed."}
            </p>
          )}
          <AmountField id="planned-amount" value={amount} onChange={setAmount} currency={schedule.amount.currency} />
          {!potId && (
            <div className="grid gap-2">
              <Label htmlFor="planned-note">For (optional)</Label>
              <Input id="planned-note" value={note} maxLength={80} autoComplete="off" onChange={(event) => setNote(event.target.value)} />
            </div>
          )}
          <MoveError message={move.error} />
          {changed ? (
            <DialogFooter>
              <Button type="submit" size="lg" className="w-full" disabled={move.busy}>
                {move.busy && <Loader2 className="animate-spin" />} Save
              </Button>
            </DialogFooter>
          ) : stopping ? (
            <div className="grid gap-3">
              <p className="text-sm text-pretty">Stop for good? {to} gets nothing more from this.</p>
              <div className="grid grid-cols-2 gap-2">
                <Button type="button" size="lg" variant="outline" disabled={move.busy} onClick={() => setStopping(false)}>
                  Keep it
                </Button>
                <Button type="button" size="lg" disabled={move.busy} onClick={() => void change("STOP", "Stopped")}>
                  Stop it
                </Button>
              </div>
            </div>
          ) : (
            <div className="flex flex-wrap gap-2 *:flex-1">
              {paused ? (
                <Button type="button" size="lg" disabled={move.busy} onClick={() => void change("RESUME", "Back on")}>
                  Resume
                </Button>
              ) : (
                every !== "ONCE" && (
                  <>
                    <Button type="button" size="lg" variant="outline" disabled={move.busy} onClick={() => void change("SKIP", "Next one skipped")}>
                      Skip next
                    </Button>
                    <Button type="button" size="lg" variant="outline" disabled={move.busy} onClick={() => void change("PAUSE", "Paused")}>
                      Pause
                    </Button>
                  </>
                )
              )}
              <Button type="button" size="lg" variant="outline" disabled={move.busy} onClick={() => setStopping(true)}>
                Stop
              </Button>
            </div>
          )}
        </form>
      </DialogContent>
    </Dialog>
  );
}
