"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { money, shortMoney } from "@/lib/billing/plans";
import type { Results } from "@/lib/merchant/subscriptions";

const weekLabel = (iso: string) => new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

// What comes in without anybody at the counter, and whether the group grows.
export function SubscriptionResults({ results }: { results: Results }) {
  const { monthly, people, last_30_days: month, weeks } = results;
  const { currency } = monthly;
  const points = weeks.map((week) => ({
    label: weekLabel(week.starts_on),
    value: week.taken_minor,
    display: money({ amount_minor: week.taken_minor, currency }),
    note: week.payments === 1 ? "1 payment" : `${week.payments} payments`,
  }));
  const paying = people.active === 1 ? "1 person pays" : `${people.active} people pay`;
  return (
    <section aria-label="How subscriptions are doing" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem]" data-testid="subscription-results">
      <div className="p-6 md:p-8">
        <TrendChart points={points} label="Taken from subscriptions each week, last 12 weeks" className="text-chart-1 mt-6 h-32 cursor-crosshair md:h-40">
          {(week) => (
            <div>
              <h2 className="text-vault-muted text-sm">{week ? `Taken in the week of ${week.label}` : "Coming in every month"}</h2>
              <RollingMoney
                testId="monthly-income"
                amount={{ amountMinor: String(week?.value ?? monthly.amount_minor), currency }}
                className="mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]"
              />
              <p className="text-vault-muted mt-3 text-sm">
                {week ? week.note : `${paying} now${people.trialing > 0 ? `, and ${people.trialing} more on a free trial` : ""}. Yearly and weekly plans are spread over months.`}
              </p>
            </div>
          )}
        </TrendChart>
        <div className="text-vault-muted mt-3 flex justify-between text-xs">
          <span>{points[0]?.label}</span>
          <span>This week so far</span>
        </div>
      </div>
      <dl className="grid border-t border-white/12 max-sm:divide-y sm:grid-cols-2 xl:auto-cols-fr xl:grid-flow-col xl:grid-cols-none xl:divide-x [&>*]:border-white/12">
        <Figure label="Taken" value={shortMoney(month.taken)} note="In 30 days, before fees" />
        <Figure label="Joined" value={String(month.joined)} note="In 30 days" />
        <Figure label="Left" value={String(month.left)} note="In 30 days" />
        <Figure label="Saved by trying again" value={shortMoney(month.recovered)} note="Failed at first, paid later" />
        {month.used > 0 && <Figure label="Used at the counter" value={String(month.used)} note="In 30 days" />}
      </dl>
    </section>
  );
}

function Figure({ label, value, note }: { label: string; value: string; note: string }) {
  return (
    <div className="px-6 py-5 max-sm:flex max-sm:items-baseline max-sm:justify-between max-sm:gap-4 md:px-8">
      <dt className="text-vault-muted text-sm">{label}</dt>
      <dd className="max-sm:text-right">
        <span className="tabular block text-xl font-semibold tracking-tight sm:mt-1 sm:text-2xl">{value}</span>
        <span className="text-vault-muted text-xs">{note}</span>
      </dd>
    </div>
  );
}
