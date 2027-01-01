"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { changeSchedule, payOut } from "@/app/(merchant)/dashboard/payouts/actions";
import { Form } from "@/components/Form";
import { Calendar, Landmark, Loader2 } from "@/components/icons";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { restMoney } from "@/lib/merchant/format";
import { amountProblem, bankWords, instantFee, ordinal, scheduleWords, WEEKDAYS, whyNotInstant, type PayoutOptions, type Schedule, type Speed } from "@/lib/merchant/payOut";
import { parseMoney } from "@/lib/money";
import { useAction } from "@/lib/reach";
import { cn } from "@/lib/utils";

const TIME: Record<Speed, string> = { instant: "Within 30 minutes, any day", standard: "About 2 business days" };

// Takes the options as they were when the dialog opened, so a page that
// refreshes underneath never changes the fee someone is about to agree to.
export function PayOutButton({ options }: { options: PayoutOptions }) {
  const [state, submit, pending] = useAction(payOut);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
  const [offer, setOffer] = useState(options);
  const [opened, setOpened] = useState(0);
  const sent = dialog.shown?.ok ? dialog.shown.payout : null;
  const refused = Boolean(state && !state.ok && !state.retry);
  const [refreshed, setRefreshed] = useState(state);
  // A refusal means something changed: show the new figures with it.
  if (refused && refreshed !== state) {
    setRefreshed(state);
    setOffer(options);
  }

  return (
    <Dialog
      open={dialog.open}
      onOpenChange={(open) => {
        if (open) {
          setOffer(options);
          setOpened((n) => n + 1);
        }
        dialog.onOpenChange(open);
      }}
    >
      <DialogTrigger asChild>
        <Button variant="gold" size="lg" disabled={Boolean(options.blocked) && !dialog.open}>
          <Landmark /> Pay out now
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        {sent ? (
          <div className="grid gap-5">
            <DialogHeader>
              <DialogTitle>{restMoney(sent.amount, sent.currency)} is on its way</DialogTitle>
              <DialogDescription>
                It is going to {bankWords({ name: sent.bank_name, last4: sent.bank_last4 })} and should be there {sent.method === "instant" ? "within 30 minutes" : "in about 2 business days"}. We will email you when it lands.
              </DialogDescription>
            </DialogHeader>
            <DialogFooter>
              <Button variant="outline" onClick={dialog.close}>
                Done
              </Button>
              <Button asChild>
                <Link href={`/dashboard/payouts/${sent.id}`}>Follow this payout</Link>
              </Button>
            </DialogFooter>
          </div>
        ) : (
          <PayOutForm key={opened} options={offer} action={action} pending={pending} error={<FormError state={dialog.shown} />} />
        )}
      </DialogContent>
    </Dialog>
  );
}

function PayOutForm({ options, action, pending, error }: { options: PayoutOptions; action: (form: FormData) => void; pending: boolean; error: React.ReactNode }) {
  const { currency, payable, instant } = options;
  const money = (minor: number) => restMoney(minor, currency);
  const plain = (minor: number) => (minor / 100).toFixed(2);
  const [typed, setTyped] = useState(plain(payable));
  const [wanted, setSpeed] = useState<Speed>("standard");
  const speed: Speed = instant.blocked ? "standard" : wanted;
  const parsed = parseMoney(typed, currency.toUpperCase());
  const amount = parsed && Number(parsed.amountMinor);
  const problem = amountProblem(amount, speed, options, money);
  const fee = speed === "instant" && amount ? instantFee(amount, instant) : 0;
  const lands = amount ? amount - fee : 0;

  return (
    <Form action={action} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>Pay out now</DialogTitle>
        <DialogDescription>To {bankWords(options.bank)}.</DialogDescription>
      </DialogHeader>
      <input type="hidden" name="currency" value={currency} />
      <input type="hidden" name="fee" value={fee} />
      <div className="grid gap-2">
        <div className="flex items-baseline justify-between gap-3">
          <Label htmlFor="payout-amount">Amount in US dollars</Label>
          <button type="button" className="text-sm underline underline-offset-4" onClick={() => setTyped(plain(payable))}>
            All of it
          </button>
        </div>
        <div className="relative">
          <span className="text-muted-foreground pointer-events-none absolute top-1/2 left-4 -translate-y-1/2 text-xl" aria-hidden>
            $
          </span>
          <Input
            id="payout-amount"
            name="amount"
            value={typed}
            onChange={(event) => setTyped(event.target.value)}
            inputMode="decimal"
            autoComplete="off"
            className="tabular h-14 pl-9 text-2xl font-semibold md:text-2xl"
            aria-describedby="payout-amount-note"
            aria-invalid={problem ? true : undefined}
            required
          />
        </div>
        <p id="payout-amount-note" className={cn("text-xs", problem ? "text-destructive" : "text-muted-foreground")}>
          {problem ?? `${money(payable)} is ready to go.`}
          {!problem && options.owed > 0 && ` ${money(options.owed)} stays back for fees you owe.`}
        </p>
      </div>
      <fieldset className="grid gap-2">
        <legend className="mb-2 text-sm font-medium">How fast</legend>
        <Choice name="method" value="standard" checked={speed === "standard"} onPick={setSpeed} label="Standard" hint={TIME.standard} aside="Free" />
        <Choice
          name="method"
          value="instant"
          checked={speed === "instant"}
          onPick={setSpeed}
          label="Instant"
          hint={whyNotInstant(instant.blocked) ?? TIME.instant}
          aside={instant.blocked ? null : amount ? `${money(instantFee(amount, instant))} fee` : `${instant.fee_bps / 100}% fee`}
          disabled={Boolean(instant.blocked)}
        />
      </fieldset>
      <dl className="tabular grid grid-cols-[1fr_auto] gap-x-4 gap-y-1.5 border-t pt-4 text-sm" aria-live="polite">
        <dt className="text-muted-foreground">Leaves your balance</dt>
        <dd className="text-right">{money(amount ?? 0)}</dd>
        <dt className="text-muted-foreground">Fee</dt>
        <dd className="text-right">{fee ? money(fee) : "Free"}</dd>
        <dt className="font-medium">Reaches your bank</dt>
        <dd className="text-right font-semibold" data-testid="payout-lands">
          {money(problem ? 0 : lands)}
        </dd>
      </dl>
      {error}
      <DialogFooter>
        <Button type="submit" size="lg" className="w-full" disabled={pending || Boolean(problem)}>
          {pending && <Loader2 className="animate-spin" />}
          {problem ? "Pay out" : `Pay out ${money(lands)}`}
        </Button>
      </DialogFooter>
    </Form>
  );
}

type ChoiceProps<T extends string> = {
  name: string;
  value: T;
  checked: boolean;
  onPick: (value: T) => void;
  label: string;
  hint?: string;
  aside?: string | null;
  disabled?: boolean;
};

function Choice<T extends string>({ name, value, checked, onPick, label, hint, aside, disabled }: ChoiceProps<T>) {
  return (
    <label
      className={cn(
        "has-focus-visible:ring-ring/50 flex items-center justify-between gap-4 rounded-2xl border px-4 py-3 has-focus-visible:ring-[3px]",
        checked ? "border-primary bg-primary/5" : !disabled && "hover:bg-muted/60",
        disabled ? "cursor-not-allowed" : "cursor-pointer",
      )}
    >
      <input type="radio" name={name} value={value} checked={checked} onChange={() => onPick(value)} disabled={disabled} className="sr-only" />
      <span className="min-w-0">
        <span className={cn("block text-sm font-medium", disabled && "text-muted-foreground")}>{label}</span>
        {hint && <span className="text-muted-foreground block text-xs text-pretty">{hint}</span>}
      </span>
      {aside && <span className="tabular shrink-0 text-sm font-medium">{aside}</span>}
    </label>
  );
}

const FREQUENCIES: { value: Schedule["frequency"]; label: string; hint: string }[] = [
  { value: "daily", label: "Every day", hint: "Whatever is ready goes out overnight." },
  { value: "weekly", label: "Every week", hint: "One payout on the day you choose." },
  { value: "monthly", label: "Every month", hint: "One payout on the date you choose." },
  { value: "manual", label: "Only when I ask", hint: "Money waits in your balance until you pay out." },
];

export function ScheduleButton({ schedule }: { schedule: Schedule }) {
  const [state, action, pending] = useAction(changeSchedule);
  const dialog = useDialogState(state, pending);
  const { close } = dialog;
  const saved = dialog.shown?.ok ? dialog.shown.schedule : null;
  useEffect(() => {
    if (!saved) return;
    const when = scheduleWords(saved);
    toast.success(saved.frequency === "manual" ? "Payouts now wait until you ask." : `Payouts now go out: ${when.charAt(0).toLowerCase()}${when.slice(1)}.`);
    close();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once per answer
  }, [saved]);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline" size="sm">
          <Calendar /> Change
          <span className="sr-only">when payouts go out</span>
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <ScheduleForm schedule={schedule} action={action} pending={pending} error={<FormError state={dialog.shown} />} />
      </DialogContent>
    </Dialog>
  );
}

function ScheduleForm({ schedule, action, pending, error }: { schedule: Schedule; action: (form: FormData) => void; pending: boolean; error: React.ReactNode }) {
  const [frequency, setFrequency] = useState(schedule.frequency);
  const [weekday, setWeekday] = useState(String(schedule.weekday ?? 1));
  const [day, setDay] = useState(String(schedule.day_of_month ?? 1));
  return (
    <Form action={action} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>When payouts go out</DialogTitle>
        <DialogDescription>Regular payouts are free. You can still pay out in between.</DialogDescription>
      </DialogHeader>
      <fieldset className="grid gap-2">
        <legend className="sr-only">How often</legend>
        {FREQUENCIES.map((option) => (
          <Choice key={option.value} name="frequency" {...option} checked={frequency === option.value} onPick={setFrequency} />
        ))}
      </fieldset>
      {frequency === "weekly" && (
        <div className="grid gap-2">
          <Label htmlFor="payout-weekday">On which day</Label>
          <input type="hidden" name="weekday" value={weekday} />
          <Select value={weekday} onValueChange={setWeekday}>
            <SelectTrigger id="payout-weekday" className="w-full">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {WEEKDAYS.map((name, i) => (
                <SelectItem key={name} value={String(i + 1)}>
                  {name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </div>
      )}
      {frequency === "monthly" && (
        <div className="grid gap-2">
          <Label htmlFor="payout-day">On which date</Label>
          <input type="hidden" name="day_of_month" value={day} />
          <Select value={day} onValueChange={setDay}>
            <SelectTrigger id="payout-day" className="w-full">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {Array.from({ length: 28 }, (_, i) => i + 1).map((n) => (
                <SelectItem key={n} value={String(n)}>
                  The {ordinal(n)}
                </SelectItem>
              ))}
              <SelectItem value="31">The last day</SelectItem>
            </SelectContent>
          </Select>
        </div>
      )}
      {error}
      <DialogFooter>
        <Button type="submit" size="lg" className="w-full" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Save
        </Button>
      </DialogFooter>
    </Form>
  );
}
