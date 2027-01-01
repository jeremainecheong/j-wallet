"use client";

import Link from "next/link";
import { useState } from "react";
import { Check } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { LIMITS, rateText, shortMoney } from "@/lib/billing/plans";
import type { LimitName, Plan } from "@/lib/billing/types";
import { bestPlan, monthByCard, monthOn, PRICE_LIST } from "@/lib/pricing";
import { cn } from "@/lib/utils";
import { MonthSliders, USUAL_MONTH } from "./MonthSliders";

const whole = (minor: number) => shortMoney({ amount_minor: Math.round(minor / 100) * 100, currency: "USD" });

// What the reader's own month would cost: the three sliders, and under them the price list with each plan priced for that month.
// The cheapest one is filled, so it is found rather than guessed.
export function PlanTable() {
  const [month, setMonth] = useState(USUAL_MONTH);
  const best = bestPlan(month);
  return (
    <>
      <section aria-labelledby="your-month" className="dark bg-navy grid gap-x-16 gap-y-8 rounded-[1.75rem] p-6 max-[22rem]:p-5 md:grid-cols-[1fr_1.3fr] md:p-10 lg:p-12">
        <div>
          <h2 id="your-month" className="font-display text-[2rem] leading-[1.06] text-balance md:text-[2.5rem]">
            What would your month cost?
          </h2>
          <p className="mt-4 text-pretty text-[#c3cfe0]" aria-live="polite">
            By card alone, at the usual 2.9% + 30¢, this month would cost <strong className="tabular text-foreground">{whole(monthByCard(month))}</strong>. The plan that costs you least is filled in.
          </p>
        </div>
        <MonthSliders month={month} onChange={setMonth} />
      </section>
      <ul className="mt-4 grid grid-cols-1 gap-4 md:mt-5 lg:grid-cols-3 lg:gap-5">
        {PRICE_LIST.map((plan) => (
          <PlanCard key={plan.id} plan={plan} best={plan === best} cost={monthOn(plan, month)} />
        ))}
      </ul>
    </>
  );
}

function PlanCard({ plan, best, cost }: { plan: Plan; best: boolean; cost: number }) {
  const { currency } = plan.price;
  return (
    <li className={cn("flex flex-col rounded-[1.75rem] border p-6 transition-colors duration-300 max-[22rem]:p-5 md:p-8", best && "border-transparent bg-[#8f9d86] text-[#161a17]")}>
      <div className="flex min-h-8 items-center justify-between gap-2">
        <h2 className="text-xl font-semibold tracking-tight">{plan.name}</h2>
        {best && <span className="rounded-full bg-white px-3.5 py-1.5 text-sm font-medium">Lowest for you</span>}
      </div>
      <p className="mt-3">
        <span className="tabular text-[4rem] leading-none font-[650] tracking-[-0.045em]">{shortMoney(plan.price)}</span>
        <span> a month</span>
      </p>
      <p className={cn("mt-4 text-pretty lg:min-h-12", !best && "text-muted-foreground")}>{plan.description}</p>

      <dl className="mt-5 grid gap-3">
        <div className="flex items-baseline justify-between gap-4">
          <dt>Paid from a balance</dt>
          <dd className="tabular text-xl font-semibold">{rateText(plan.rates.wallet, currency)}</dd>
        </div>
        <div className="flex items-baseline justify-between gap-4">
          <dt>Paid by card</dt>
          <dd className="tabular">{rateText(plan.rates.card, currency)}</dd>
        </div>
        <div className={cn("mt-1 flex min-h-15 items-center justify-between gap-4 rounded-[0.875rem] px-4", best ? "bg-white" : "bg-[#e6ece3]")}>
          <dt>Your month, all in</dt>
          <dd className="tabular text-[1.4rem] font-semibold tracking-tight" data-testid={`month-${plan.id}`}>
            {whole(cost)}
          </dd>
        </div>
      </dl>

      <ul className="mt-6 mb-8 grid gap-2.5">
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
      <Button asChild size="lg" variant={best ? "default" : "outline"} className={cn("mt-auto w-full", best && "bg-[#161a17] text-white hover:bg-[#2b312c]")}>
        <Link href="/sign-up">Start with {plan.price.amount_minor === 0 ? plan.name : "Starter, then move up"}</Link>
      </Button>
    </li>
  );
}

function Feature({ children }: { children: React.ReactNode }) {
  return (
    <li className="flex gap-2.5">
      <Check className="mt-1 size-4 shrink-0" aria-hidden />
      <span className="text-pretty">{children}</span>
    </li>
  );
}
