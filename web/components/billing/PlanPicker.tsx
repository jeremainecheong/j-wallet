"use client";

import { useId, useState } from "react";
import { choosePlan } from "@/app/(merchant)/dashboard/billing/actions";
import { Form } from "@/components/Form";
import { Check, Loader2 } from "@/components/icons";
import { FormError, useDialogState } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { cheapestPlan, day, LIMITS, monthlyCost, moveTo, rateText, SALES_STEPS, shortMoney, type Move } from "@/lib/billing/plans";
import type { Billing, LimitName, Plan } from "@/lib/billing/types";
import { cn } from "@/lib/utils";

type Current = Pick<Billing, "plan" | "pending_plan" | "status" | "current_period_end">;

// The plans side by side, priced for what the shop sells rather than in the abstract.
export function PlanPicker({
  plans,
  billing,
  canManage,
  startAt,
  averagePayment,
}: {
  plans: Plan[];
  billing: Current;
  canManage: boolean;
  startAt: number;
  // In minor units: turns sales into a number of payments.
  averagePayment: number;
}) {
  const [step, setStep] = useState(startAt);
  const slider = useId();
  const currency = billing.plan.price.currency;
  const volume = SALES_STEPS[step] * 100;
  const payments = Math.round(volume / averagePayment);
  const best = cheapestPlan(plans, volume, payments);
  const sales = shortMoney({ amount_minor: volume, currency });

  return (
    <section aria-labelledby="billing-plans" className="grid gap-8">
      <div className="grid gap-6 md:grid-cols-[1fr_24rem] md:items-end">
        <div className="space-y-2">
          <h2 id="billing-plans" className="font-display text-[2.1rem] leading-[1.06]">
            Find your plan
          </h2>
          <p className="text-muted-foreground max-w-md text-pretty">
            Drag to what you sell in a month and see what each plan would cost, fees included.
          </p>
        </div>
        <div>
          <label htmlFor={slider} className="flex items-baseline justify-between">
            <span>Monthly sales</span>
            <output htmlFor={slider} className="tabular text-2xl font-semibold tracking-tight">
              {sales}
            </output>
          </label>
          <input
            id={slider}
            type="range"
            min={0}
            max={SALES_STEPS.length - 1}
            value={step}
            onChange={(event) => setStep(Number(event.target.value))}
            aria-valuetext={`${sales} a month`}
            style={{ "--at": step / (SALES_STEPS.length - 1) } as React.CSSProperties}
            className="slider [--fill:var(--primary)]"
          />
        </div>
      </div>
      <ul className="grid gap-4 lg:grid-cols-3 lg:gap-5">
        {plans.map((plan) => (
          <PlanCard
            key={plan.id}
            plan={plan}
            billing={billing}
            canManage={canManage}
            best={best?.id === plan.id}
            cost={monthlyCost(plan, volume, payments)}
          />
        ))}
      </ul>
      <p className="text-muted-foreground text-xs text-pretty">
        Estimates assume card payments of about {shortMoney({ amount_minor: averagePayment, currency })} each. Payments from a jwallet
        balance cost you less.
      </p>
    </section>
  );
}

function PlanCard({
  plan,
  billing,
  canManage,
  best,
  cost,
}: {
  plan: Plan;
  billing: Current;
  canManage: boolean;
  best: boolean;
  cost: number;
}) {
  const move = moveTo(plan, billing);
  const { currency } = plan.price;
  const mine = move === "current" || move === "keep";
  return (
    <li
      data-testid={`plan-${plan.id}`}
      className={cn(
        "flex flex-col gap-6 rounded-[1.75rem] border p-6 transition-[border-color,background-color] duration-300 md:p-7",
        best && "border-primary bg-accent",
      )}
    >
      <div className="flex min-h-6 items-center justify-between gap-2">
        <h3 className="text-[1.15rem] font-semibold tracking-tight">{plan.name}</h3>
        {mine ? <Badge variant="outline">Your plan</Badge> : best ? <Badge>Lowest cost</Badge> : null}
      </div>
      <div>
        <p>
          <span className="tabular text-[2.75rem] leading-none font-semibold tracking-[-0.045em]">{shortMoney(plan.price)}</span>
          <span className="text-muted-foreground ml-1 text-sm"> a month</span>
        </p>
        <p className="text-muted-foreground mt-2 min-h-10 text-sm text-pretty">{plan.description}</p>
      </div>
      <div className="border-foreground/12 flex items-baseline justify-between gap-4 border-y py-3.5" aria-live="polite">
        <p className="text-muted-foreground text-sm">With fees, about</p>
        <p className="tabular text-xl font-semibold tracking-tight" data-testid="plan-cost">
          {shortMoney({ amount_minor: Math.round(cost / 100) * 100, currency })}
        </p>
      </div>
      <ul className="grid gap-2.5 text-sm">
        <Feature>{rateText(plan.rates.card, currency)} on card payments</Feature>
        <Feature>{rateText(plan.rates.wallet, currency)} on jwallet balance payments</Feature>
        <Feature>
          {plan.included_payments === null
            ? "No limit on payments"
            : `${plan.included_payments.toLocaleString("en-US")} payments included, then ${shortMoney(plan.overage_price)} each`}
        </Feature>
        {(Object.keys(LIMITS) as LimitName[]).map((name) => (
          <Feature key={name}>
            {plan.limits[name] === undefined ? "Unlimited" : `Up to ${plan.limits[name]}`} {LIMITS[name].replace(/^[A-Z](?=[a-z])/, (c) => c.toLowerCase())}
          </Feature>
        ))}
      </ul>
      <div className="mt-auto pt-1">
        <PlanAction plan={plan} billing={billing} move={move} canManage={canManage} best={best} />
      </div>
    </li>
  );
}

function Feature({ children }: { children: React.ReactNode }) {
  return (
    <li className="flex gap-2.5">
      <Check className="text-primary mt-0.5 size-4 shrink-0" aria-hidden />
      <span className="text-pretty">{children}</span>
    </li>
  );
}

function PlanAction({ plan, billing, move, canManage, best }: { plan: Plan; billing: Current; move: Move; canManage: boolean; best: boolean }) {
  if (move === "current") return <Settled>This is your plan</Settled>;
  if (move === "scheduled") return <Settled>Starts {day(billing.current_period_end)}</Settled>;
  if (!canManage) return <Settled>Owners and admins can change plans</Settled>;
  // The first paid plan and staying put need no second question: one goes to a payment page, the other undoes a change.
  if (move === "subscribe" || move === "keep") {
    return <PlanForm plan={plan} label={move === "keep" ? `Stay on ${plan.name}` : `Choose ${plan.name}`} variant={best || move === "keep" ? "default" : "outline"} />;
  }
  return <ChangeDialog plan={plan} billing={billing} upgrade={move === "upgrade"} best={best} />;
}

function Settled({ children }: { children: React.ReactNode }) {
  return <p className="text-muted-foreground flex h-11 items-center justify-center text-sm">{children}</p>;
}

function PlanForm({ plan, label, variant }: { plan: Plan; label: string; variant: "default" | "outline" }) {
  const [state, action, pending] = useToastAction(choosePlan, `You are on ${plan.name}`);
  return (
    <Form action={action} className="grid gap-2">
      <input type="hidden" name="plan" value={plan.id} />
      <Button type="submit" size="lg" variant={variant} disabled={pending} className="w-full">
        {pending && <Loader2 className="animate-spin" />}
        {label}
      </Button>
      <FormError state={state} />
    </Form>
  );
}

function ChangeDialog({ plan, billing, upgrade, best }: { plan: Plan; billing: Current; upgrade: boolean; best: boolean }) {
  const ends = day(billing.current_period_end);
  const [state, action, pending] = useToastAction(choosePlan, upgrade ? `You are on ${plan.name}` : `${plan.name} starts ${ends}`);
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="lg" variant={best ? "default" : "outline"} className="w-full">
          Move to {plan.name}
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Move to {plan.name}?</DialogTitle>
            <DialogDescription>
              {upgrade
                ? `Your new rates start right away. Today we charge your card the difference for the time left until ${ends}, then ${shortMoney(plan.price)} a month.`
                : `You keep ${billing.plan.name} until ${ends}, which you have already paid for. After that you are on ${plan.name}. Keys, webhooks and teammates you have now stay.`}
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="plan" value={plan.id} />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              {upgrade ? `Pay and move to ${plan.name}` : `Move on ${ends}`}
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
