"use client";

// Payments planned ahead: what leaves next, and a sheet to change, skip, pause or stop each.
import { DeskCalendar } from "@/components/buyer/DeskCalendar";
import { Loader2, Pause, Plus } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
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
import { AmountField, DidNotLoad, MoveError, Nothing, Tab, ViewHeader } from "./parts";
import { useWalletMove } from "./useWalletMove";

type Props = { schedules: Schedule[] | null; failed: boolean; currency: string; onChanged: () => void; onNew: () => void };

export function PlannedView({ schedules, failed, currency, onChanged, onNew }: Props) {
  const [openId, setOpenId] = useState<string | null>(null);
  if (!schedules) return failed ? <DidNotLoad what="Your planned payments" onRetry={onChanged} /> : <Skeleton className="h-96 rounded-[1.25rem]" />;
  const open = schedules.find(({ id }) => id === openId);
  const soon = leaving(schedules, currency);
  // Next first. What is paused has no day to wait for.
  const order = [...schedules].sort((a, b) => Number(a.paused) - Number(b.paused) || (a.nextOn ?? "~").localeCompare(b.nextOn ?? "~"));
  return (
    <Tab
      side={
        <>
          <ViewHeader title="Planned" note={soon.amountMinor === "0" ? "Money that moves on a date you choose." : `${formatMoney(soon)} leaves in the next 30 days.`} />
          {schedules.length > 0 && (
            <Button size="lg" className="mt-6" onClick={onNew}>
              <Plus /> Plan a payment
            </Button>
          )}
          <DeskCalendar
            leaves={order.flatMap((one) => (one.nextOn && !one.paused ? { id: one.id, day: one.nextOn, what: one.note ?? destination(one), amount: formatMoney(one.amount) } : []))}
            className="mt-14 ml-2 -rotate-2 max-lg:hidden"
          />
        </>
      }
    >
      {schedules.length === 0 ? (
        <Nothing
          art="calendar"
          title="Nothing planned"
          action={
            <Button size="lg" onClick={onNew}>
              Plan a payment
            </Button>
          }
        >
          Rent on the 1st, or an allowance every Friday. Set it once and it goes by itself.
        </Nothing>
      ) : (
        <ul className="divide-y border-y" data-testid="planned">
          {order.map((schedule, i) => (
            <li key={schedule.id} className="stagger-in" style={{ "--i": i } as React.CSSProperties}>
              <PlannedRow schedule={schedule} onOpen={() => setOpenId(schedule.id)} />
            </li>
          ))}
        </ul>
      )}
      {open && <PlannedDialog key={open.id} schedule={open} onClose={() => setOpenId(null)} onChanged={onChanged} />}
    </Tab>
  );
}

const OFTEN: Record<Schedule["every"], string> = { ONCE: "Once", WEEK: "Every week", FORTNIGHT: "Every two weeks", MONTH: "Every month" };

// The day it leaves, as a leaf of a calendar, and what leaves then.
export function PlannedRow({ schedule, onOpen }: { schedule: Schedule; onOpen: () => void }) {
  const { amount, note, every, nextOn, paused, missedWhy } = schedule;
  const to = destination(schedule);
  const when = nextOn ? nextDay(nextOn) : null;
  const [year, month, day] = (nextOn ?? "").split("-").map(Number);
  return (
    <button
      type="button"
      onClick={onOpen}
      className="pressable hover:bg-primary/4 focus-visible:ring-ring/50 -mx-2.5 flex w-[calc(100%+(var(--spacing)*5))] items-center gap-4 rounded-2xl px-2.5 py-4 text-left outline-none focus-visible:ring-[3px]"
    >
      <span aria-hidden className={cn("bg-vault grid size-15 shrink-0 place-content-center rounded-[0.875rem] text-center leading-none", paused && "opacity-60")}>
        {paused || !nextOn ? (
          <Pause className="size-6" />
        ) : (
          <>
            <span className="text-xs font-semibold">{new Date(year, month - 1, 1).toLocaleDateString("en-US", { month: "short" })}</span>
            <span className="tabular mt-1 text-[1.5rem] font-semibold tracking-tight">{day}</span>
          </>
        )}
      </span>
      <span className="min-w-0 flex-1">
        <span className="flex items-baseline justify-between gap-3 text-[1.05rem] big-text:flex-col">
          <span className="min-w-0 truncate font-semibold tracking-tight">{note ?? to}</span>
          <span className={cn("tabular shrink-0 font-semibold", paused && "text-muted-foreground")}>{formatMoney(amount)}</span>
        </span>
        <span className="text-muted-foreground mt-0.5 flex justify-between gap-3 text-sm big-text:flex-col">
          <span className="min-w-0 truncate">{note ? `To ${to}` : OFTEN[every]}</span>
          <span className="shrink-0">{paused ? "Paused" : when === "Today" || when === "Tomorrow" ? when : <>{note && OFTEN[every]}<span className="sr-only"> {when}</span></>}</span>
        </span>
        {missedWhy && <span className="text-warning mt-1 block text-sm text-pretty">{missedWhy}</span>}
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
