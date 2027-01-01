"use client";

import Link from "next/link";
import { useState } from "react";
import { changePlan, changeSubscriber, createPlan, handOver } from "@/app/(merchant)/dashboard/subscriptions/actions";
import { Loader2, Plus } from "@/components/icons";
import { ShareLink } from "@/components/links/ShareLink";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { counted, includesText } from "@/lib/includes";
import { headCount, people, termsText, who, type Plan, type Subscriber } from "@/lib/merchant/subscriptions";
import { useAction } from "@/lib/reach";
import { cn } from "@/lib/utils";

const PERIODS = [
  { value: "week:1", label: "Every week" },
  { value: "week:2", label: "Every 2 weeks" },
  { value: "month:1", label: "Every month" },
  { value: "month:3", label: "Every 3 months" },
  { value: "month:6", label: "Every 6 months" },
  { value: "year:1", label: "Every year" },
];

const IDEAS: Record<string, string>[] = [
  { name: "Day pass", description: "Come in once a day, every day we are open.", amount: "39.00", period: "month:1", trial_days: "7", includes: "visit", includes_count: "1", includes_every: "day" },
  { name: "Box of the month", description: "Our pick of what is new, ready to collect.", amount: "16.00", period: "month:1", trial_days: "" },
  { name: "Friends of the shop", description: "10% off everything and first pick of new things.", amount: "60.00", period: "year:1", trial_days: "" },
];

type Fields = Record<string, string>;
const EMPTY: Fields = { period: "month:1", includes_every: "day" };

export function NewPlanDialog() {
  const [state, submit, pending] = useAction(createPlan);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
  // React empties a form after each submit, so what was typed is kept here for a second try.
  const [typed, setTyped] = useState<Fields>(EMPTY);
  const made = dialog.shown?.ok ? dialog.shown : null;
  const field = (name: string) => ({
    id: `plan-${name}`,
    name,
    value: typed[name] ?? "",
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setTyped((all) => ({ ...all, [name]: event.target.value })),
  });
  return (
    <Dialog
      open={dialog.open}
      onOpenChange={(next) => {
        if (next && state?.ok) setTyped(EMPTY);
        dialog.onOpenChange(next);
      }}
    >
      <DialogTrigger asChild>
        <Button>
          <Plus /> New plan
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        {made ? (
          <div className="grid grid-cols-1 gap-5">
            <DialogHeader>
              <DialogTitle>{made.plan.name} is open</DialogTitle>
              <DialogDescription>Send the link, or print the code and put it on the counter.</DialogDescription>
            </DialogHeader>
            <ShareLink url={made.url} title={made.plan.name} />
            <DialogFooter>
              <Button asChild variant="outline">
                <Link href={`/dashboard/subscriptions/plans/${made.plan.id}`}>View plan</Link>
              </Button>
              <Button onClick={dialog.close}>Done</Button>
            </DialogFooter>
          </div>
        ) : (
          <form action={action} className="grid grid-cols-1 gap-5">
            <DialogHeader>
              <DialogTitle>New plan</DialogTitle>
              <DialogDescription>People join once and pay by themselves after that. The price cannot be changed later.</DialogDescription>
            </DialogHeader>
            <div className="flex flex-wrap gap-2" role="group" aria-label="Start from an idea">
              {IDEAS.map((idea) => (
                <Button key={idea.name} type="button" size="sm" variant="secondary" onClick={() => setTyped({ ...EMPTY, ...idea })}>
                  {idea.name}
                </Button>
              ))}
            </div>
            <div className="grid gap-2">
              <Label htmlFor="plan-name">Name</Label>
              <Input {...field("name")} placeholder="Day pass" maxLength={60} autoComplete="off" required />
            </div>
            <div className="grid gap-2">
              <Label htmlFor="plan-description">What do people get? (optional)</Label>
              <Textarea {...field("description")} placeholder="One visit on any day we are open." maxLength={280} />
            </div>
            <Included typed={typed} field={field} onEvery={(every) => setTyped((all) => ({ ...all, includes_every: every }))} />
            <fieldset>
              <legend className="mb-2 text-sm font-medium">They pay</legend>
              <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
                {PERIODS.map(({ value, label }) => (
                  <label
                    key={value}
                    className={cn(
                      "has-focus-visible:ring-ring/50 flex min-h-11 cursor-pointer items-center justify-center rounded-2xl border px-2 text-center text-sm font-medium has-focus-visible:ring-[3px]",
                      typed.period === value ? "border-primary bg-primary/5" : "hover:bg-muted/60",
                    )}
                  >
                    <input type="radio" name="period" value={value} checked={typed.period === value} onChange={() => setTyped((all) => ({ ...all, period: value }))} className="sr-only" />
                    {label}
                  </label>
                ))}
              </div>
            </fieldset>
            <div className="grid grid-cols-2 gap-3">
              <div className="grid content-start gap-2">
                <Label htmlFor="plan-amount">Price (USD)</Label>
                <Input {...field("amount")} inputMode="decimal" className="tabular" placeholder="24.00" autoComplete="off" required />
              </div>
              <div className="grid content-start gap-2">
                <Label htmlFor="plan-trial_days">Free days first</Label>
                <Input {...field("trial_days")} inputMode="numeric" className="tabular" placeholder="None" autoComplete="off" />
              </div>
            </div>
            <OfferToMembers checked={typed.switchable !== "no"} onChange={(on) => setTyped((all) => ({ ...all, switchable: on ? "yes" : "no" }))} />
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Create plan
              </Button>
            </DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

// Whether people on another plan find this one under Switch plan.
function OfferToMembers({ checked, onChange }: { checked: boolean; onChange: (on: boolean) => void }) {
  return (
    <div className="flex items-start gap-3">
      <Checkbox id="plan-switchable" name="switchable" value="1" checked={checked} onCheckedChange={(next) => onChange(next === true)} className="mt-0.5" />
      <Label htmlFor="plan-switchable" className="grid gap-1 leading-snug font-normal">
        <span className="font-medium">Members of your other plans can switch to it</span>
        <span className="text-muted-foreground">Off means only people with the link can join.</span>
      </Label>
    </div>
  );
}

// Something to use at the counter. The sentence under it is what customers will read.
function Included({ typed, field, onEvery }: { typed: Fields; field: (name: string) => React.ComponentProps<"input">; onEvery: (every: string) => void }) {
  const [unit, periods] = typed.period.split(":");
  const period = { unit: unit.toUpperCase() as "MONTH", count: Number(periods) };
  const every = typed.includes_every === "period" ? "period" : "day";
  const name = typed.includes?.trim();
  const count = Number(typed.includes_count || 1) || 1;
  return (
    <fieldset className="grid gap-2">
      <legend className="mb-2 text-sm font-medium">To use at the counter (optional)</legend>
      <div className="grid grid-cols-[4.5rem_minmax(0,1fr)] gap-2">
        <Input {...field("includes_count")} aria-label="How many" inputMode="numeric" className="tabular" placeholder="1" autoComplete="off" />
        <Input {...field("includes")} aria-label="Of what" placeholder="visit" maxLength={40} autoComplete="off" autoCapitalize="none" />
      </div>
      <div className="grid grid-cols-2 gap-2">
        {[
          { value: "day", label: "Every day" },
          { value: "period", label: "Each time they pay" },
        ].map(({ value, label }) => (
          <label
            key={value}
            className={cn(
              "has-focus-visible:ring-ring/50 flex min-h-11 cursor-pointer items-center justify-center rounded-2xl border px-2 text-center text-sm font-medium has-focus-visible:ring-[3px]",
              every === value ? "border-primary bg-primary/5" : "hover:bg-muted/60",
            )}
          >
            <input type="radio" name="includes_every" value={value} checked={every === value} onChange={() => onEvery(value)} className="sr-only" />
            {label}
          </label>
        ))}
      </div>
      <p className="text-muted-foreground text-sm text-pretty" aria-live="polite">
        {name ? `${includesText({ name, count, every }, period)}. Members press a button on their phone, and your till shows it.` : "Leave it empty if there is nothing to hand over."}
      </p>
    </fieldset>
  );
}

// Closes by itself once the change went through.
function useClosingDialog<T extends object>(state: ActionResult<T>, pending: boolean) {
  const dialog = useDialogState(state, pending);
  const [handled, setHandled] = useState(state);
  if (state !== handled) {
    setHandled(state);
    if (state?.ok) dialog.close();
  }
  return dialog;
}

export function EditPlanDialog({ plan }: { plan: Plan }) {
  const [state, action, pending] = useToastAction(changePlan, "Saved");
  const [switchable, setSwitchable] = useState(plan.switchable);
  const dialog = useClosingDialog(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">Edit</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Edit this plan</DialogTitle>
            <DialogDescription>People who joined agreed to {termsText(plan)}, so the price stays. For another price, make a new plan.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={plan.id} />
          <div className="grid gap-2">
            <Label htmlFor="edit-plan-name">Name</Label>
            <Input id="edit-plan-name" name="name" defaultValue={plan.name} maxLength={60} autoComplete="off" required />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="edit-plan-description">What do people get? (optional)</Label>
            <Textarea id="edit-plan-description" name="description" defaultValue={plan.description} maxLength={280} />
          </div>
          <input type="hidden" name="asks_switchable" value="1" />
          <OfferToMembers checked={switchable} onChange={setSwitchable} />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Save
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function SwitchPlanButton({ plan }: { plan: Plan }) {
  const open = plan.status === "active";
  const [state, action, pending] = useToastAction(changePlan, ({ plan: now }) => (now.status === "active" ? "People can join again" : "Nobody new can join. Those who have it keep it."));
  return (
    <form action={action} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="id" value={plan.id} />
      <input type="hidden" name="status" value={open ? "closed" : "active"} />
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
      <Button type="submit" variant={open ? "outline" : "default"} disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        {open ? "Close to new people" : "Open again"}
      </Button>
    </form>
  );
}

export function EndPlanDialog({ plan }: { plan: Plan }) {
  const [state, action, pending] = useToastAction(changePlan, "The plan ends. Everyone on it is told by email");
  const dialog = useClosingDialog(state, pending);
  const count = headCount(plan.subscribers);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="ghost" className="text-destructive hover:text-destructive">
          End the plan
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>End {plan.name} for everyone?</DialogTitle>
            <DialogDescription>
              {count > 0 ? `${people(count)} ${count === 1 ? "has" : "have"} it. They keep what they paid for, are told by email, and are not charged again.` : "Nobody has it now."} This cannot be undone.
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={plan.id} />
          <input type="hidden" name="status" value="ended" />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="button" variant="outline" disabled={pending} onClick={dialog.close}>
              Keep it
            </Button>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              End the plan
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

// What a shop can do for one subscriber. Charging them is not among it.
export function SubscriberActions({ subscriber: sub }: { subscriber: Subscriber }) {
  if (sub.status === "canceled") return null;
  const running = sub.status === "active" || sub.status === "trialing";
  const stopping = sub.cancel_at_period_end || sub.pause_at_period_end;
  const canResume = sub.stopped_by === "shop" && ((running && stopping) || sub.status === "paused");
  return (
    <div className="flex flex-wrap items-center gap-2">
      {canResume && <ResumeButton sub={sub} />}
      {running && !stopping && <PauseSubscriber sub={sub} />}
      <CancelSubscriber sub={sub} />
    </div>
  );
}

// For a member whose phone is empty or at home.
export function HandOver({ subscriber: sub }: { subscriber: Subscriber }) {
  const [state, submit, pending] = useToastAction(handOver, ({ use }) => `Counted as used, number ${use.number}`);
  const action = useRequestKey(state, submit);
  if (!sub.includes || sub.includes.left === 0) return null;
  return (
    <form action={action} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="id" value={sub.id} />
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
      <Button type="submit" variant="outline" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        Hand over {counted(1, sub.includes.name)}
      </Button>
    </form>
  );
}

function ResumeButton({ sub }: { sub: Subscriber }) {
  const [state, action, pending] = useToastAction(changeSubscriber, "It carries on");
  return (
    <form action={action} className="flex items-center gap-2">
      <input type="hidden" name="id" value={sub.id} />
      <input type="hidden" name="action" value="resume" />
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
      <Button type="submit" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        {sub.status === "paused" ? "Start again" : "Keep it going"}
      </Button>
    </form>
  );
}

function Choices({ name, legend, options }: { name: string; legend: string; options: { value: string; label: string; hint?: string }[] }) {
  return (
    <fieldset className="grid gap-2">
      <legend className="sr-only">{legend}</legend>
      {options.map(({ value, label, hint }, i) => (
        <label key={value} className="has-focus-visible:ring-ring/50 has-checked:border-primary has-checked:bg-primary/5 cursor-pointer rounded-2xl border px-4 py-3 has-focus-visible:ring-[3px]">
          <input type="radio" name={name} value={value} defaultChecked={i === 0} className="sr-only" />
          <span className="block text-sm font-medium">{label}</span>
          {hint && <span className="text-muted-foreground block text-xs">{hint}</span>}
        </label>
      ))}
    </fieldset>
  );
}

function PauseSubscriber({ sub }: { sub: Subscriber }) {
  const [state, action, pending] = useToastAction(changeSubscriber, "It pauses when the paid time runs out");
  const dialog = useClosingDialog(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">Pause</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Pause for {who(sub)}?</DialogTitle>
            <DialogDescription>They keep what they paid for, and are told by email. Nothing is charged while it is paused.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={sub.id} />
          <input type="hidden" name="action" value="pause" />
          <Choices
            name="months"
            legend="For how long"
            options={[
              { value: "1", label: "1 month" },
              { value: "2", label: "2 months" },
              { value: "3", label: "3 months" },
              { value: "0", label: "Until you start it again" },
            ]}
          />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Pause
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

function CancelSubscriber({ sub }: { sub: Subscriber }) {
  const [state, action, pending] = useToastAction(changeSubscriber, "Ended. They are told by email");
  const dialog = useClosingDialog(state, pending);
  const running = (sub.status === "active" || sub.status === "trialing") && !sub.cancel_at_period_end;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline" className="text-destructive hover:text-destructive">
          {sub.cancel_at_period_end ? "End now" : "End subscription"}
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>End it for {who(sub)}?</DialogTitle>
            <DialogDescription>
              They are told by email and are not charged again.{!running && " It ends right away."} To give money back, refund a payment from its order.
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={sub.id} />
          <input type="hidden" name="action" value="cancel" />
          {running ? (
            <Choices
              name="when"
              legend="When"
              options={[
                { value: "later", label: sub.status === "trialing" ? "When the free days end" : "When the paid time runs out", hint: "They keep what they have until then" },
                { value: "now", label: "Right now", hint: "They lose the rest at once" },
              ]}
            />
          ) : (
            <input type="hidden" name="when" value="now" />
          )}
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              End it
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
