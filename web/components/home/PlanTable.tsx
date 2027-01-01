"use client";

import Link from "next/link";
import { useState } from "react";
import { Check } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { LIMITS, rateText, shortMoney } from "@/lib/billing/plans";
import type { LimitName, Plan } from "@/lib/billing/types";
import { bestPlan, monthByCard, monthOn, PRICE_LIST } from "@/lib/pricing";
import { cn } from "@/lib/utils";
import { MonthSliders, USUAL_MONTH } from "./MonthSliders";

const whole = (minor: number) => shortMoney({ amount_minor: Math.round(minor / 100) * 100, currency: "USD" });

// The price list with each plan priced for the reader's own month, so the lowest one is found rather than guessed.
export function PlanTable() {
  const [month, setMonth] = useState(USUAL_MONTH);
  const best = bestPlan(month);
  return (
    <>
      <ul className="grid grid-cols-1 gap-4 lg:grid-cols-3">
        {PRICE_LIST.map((plan) => (
          <PlanCard key={plan.id} plan={plan} best={plan === best} cost={monthOn(plan, month)} />
        ))}
      </ul>
      <section aria-labelledby="your-month" className="bg-card mt-4 grid gap-8 rounded-3xl border p-6 md:grid-cols-[1fr_1.4fr] md:gap-14 md:p-10">
        <div>
          <h2 id="your-month" className="font-display text-2xl leading-[1.1] md:text-3xl">
            Set it to your month
          </h2>
          <p className="text-muted-foreground mt-3 text-pretty">The totals above follow these three numbers. The plan that costs you least is outlined in pink.</p>
          <p className="mt-6 text-pretty" aria-live="polite">
            By card alone, at the usual 2.9% + 30¢, the same month would cost <strong className="tabular">{whole(monthByCard(month))}</strong>.
          </p>
        </div>
        <MonthSliders month={month} onChange={setMonth} />
      </section>
    </>
  );
}

function PlanCard({ plan, best, cost }: { plan: Plan; best: boolean; cost: number }) {
  const { currency } = plan.price;
  return (
    <li
      className={cn(
        "bg-card flex flex-col rounded-3xl border p-6 max-[22rem]:p-5 transition-[border-color,box-shadow] duration-300 md:p-7",
        "shadow-[0_24px_60px_-40px_#3a051980]",
        best && "border-gold ring-gold ring-2",
      )}
    >
      <div className="flex min-h-6 items-center justify-between gap-2">
        <h2 className="text-lg font-semibold tracking-tight">{plan.name}</h2>
        {best && <Badge className="bg-gold text-gold-foreground text-sm">Lowest for you</Badge>}
      </div>
      <p className="mt-4">
        <span className="tabular text-5xl font-semibold tracking-tight">{shortMoney(plan.price)}</span>
        <span className="text-muted-foreground"> a month</span>
      </p>
      <p className="text-muted-foreground mt-3 text-pretty">{plan.description}</p>

      <dl className="mt-7 grid gap-4 border-y py-5">
        <div className="flex items-baseline justify-between gap-4">
          <dt>Paid from a balance</dt>
          <dd className="tabular text-xl font-semibold">{rateText(plan.rates.wallet, currency)}</dd>
        </div>
        <div className="flex items-baseline justify-between gap-4">
          <dt>Paid by card</dt>
          <dd className="tabular font-medium">{rateText(plan.rates.card, currency)}</dd>
        </div>
        <div className="text-muted-foreground flex items-baseline justify-between gap-4">
          <dt>Your month, all in</dt>
          <dd className="tabular" data-testid={`month-${plan.id}`}>
            {whole(cost)}
          </dd>
        </div>
      </dl>

      <ul className="mt-5 mb-7 grid gap-2.5 text-[0.95rem]">
        <Feature>Stamps and cash back for your regulars</Feature>
        <Feature>
          {plan.included_payments === null
            ? "Any number of payments"
            : `${plan.included_payments.toLocaleString("en-US")} payments a month, then ${plan.overage_price.amount_minor}¢ each`}
        </Feature>
        {(["team_members", "api_keys", "webhook_endpoints"] as LimitName[]).map((name) => (
          <Feature key={name}>
            {plan.limits[name] === undefined ? "Any number of" : plan.limits[name]} {name === "api_keys" ? "API keys" : LIMITS[name].toLowerCase()}
          </Feature>
        ))}
      </ul>
      <Button asChild size="lg" variant={best ? "default" : "outline"} className="mt-auto w-full">
        <Link href="/sign-up">Start with {plan.price.amount_minor === 0 ? plan.name : "Starter, then move up"}</Link>
      </Button>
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
