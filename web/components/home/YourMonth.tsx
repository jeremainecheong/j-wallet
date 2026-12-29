"use client";

import Link from "next/link";
import { useState } from "react";
import { ArrowRight } from "@/components/icons";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { shortMoney } from "@/lib/billing/plans";
import { bestPlan, monthByCard, monthOn } from "@/lib/pricing";
import { MonthSliders, USUAL_MONTH } from "./MonthSliders";

const whole = (minor: number) => shortMoney({ amount_minor: Math.round(minor / 100) * 100, currency: "USD" });

// What a month of sales costs here and by card, in the shop's own numbers. It says so when cards alone would be cheaper.
export function YourMonth() {
  const [month, setMonth] = useState(USUAL_MONTH);
  const plan = bestPlan(month);
  const here = monthOn(plan, month);
  const byCard = monthByCard(month);
  const widest = Math.max(here, byCard);
  const less = byCard - here;
  return (
    <div className="bg-vault grid gap-12 overflow-hidden rounded-[2rem] px-6 py-12 md:grid-cols-2 md:gap-16 md:p-14">
      <div>
        <h2 className="font-display text-[2.35rem] leading-[1.06] text-balance md:text-[3.1rem]">What would you keep?</h2>
        <p className="text-vault-muted mt-5 max-w-sm text-[1.05rem] text-pretty">
          The more your regulars pay from their balance, the less each sale costs you. Try your own numbers.
        </p>
        <MonthSliders month={month} onChange={setMonth} className="mt-9" />
      </div>
      <div className="flex flex-col justify-between gap-10">
        <div>
          <p className="text-vault-muted text-[0.95rem]">{less >= 0 ? "You keep, extra each month" : "Costs you more each month"}</p>
          <RollingMoney
            amount={{ amountMinor: String(Math.round(Math.abs(less) / 100) * 100), currency: "USD" }}
            className="mt-2 text-[3.4rem] leading-none font-semibold tracking-tight md:text-[4.4rem]"
          />
          {less < 0 && <p className="mt-4 max-w-sm text-pretty">With few balance payments, a plain card service is cheaper. jwallet pays off once regulars use their balance.</p>}
        </div>
        <ul className="grid gap-6">
          <Bar label={`jwallet ${plan.name}, all fees`} amount={whole(here)} share={here / widest} strong />
          <Bar label="All by card, at 2.9% + 30¢" amount={whole(byCard)} share={byCard / widest} />
        </ul>
        <Link href="/pricing" className="group inline-flex w-fit items-center gap-2 rounded-full font-medium underline-offset-4 hover:underline">
          See every plan <ArrowRight className="size-4 transition-transform group-hover:translate-x-0.5" />
        </Link>
      </div>
    </div>
  );
}

function Bar({ label, amount, share, strong = false }: { label: string; amount: string; share: number; strong?: boolean }) {
  return (
    <li>
      <div className="flex items-baseline justify-between gap-4">
        <span className="text-vault-muted text-sm">{label}</span>
        <span className="tabular text-lg font-semibold">{amount}</span>
      </div>
      <div aria-hidden className="mt-2 h-2.5 overflow-hidden rounded-full bg-white/10">
        <div
          className={`h-full origin-left rounded-full transition-transform duration-500 ease-out-expo motion-reduce:transition-none ${strong ? "bg-white" : "bg-white/40"}`}
          style={{ transform: `scaleX(${share})` }}
        />
      </div>
    </li>
  );
}
