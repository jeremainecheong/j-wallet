"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { money, shortMoney } from "@/lib/billing/plans";
import type { RewardsReport } from "@/lib/merchant/rewards";

const weekLabel = (iso: string) => new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

// Does it pay? Sales to people who came back, week by week, next to what the rewards cost.
export function RewardResults({ report }: { report: RewardsReport }) {
  const { last_30_days: month, weeks, outstanding } = report;
  const currency = outstanding.currency;
  const amount = (amount_minor: number) => ({ amount_minor, currency });
  const points = weeks.map((week) => ({
    label: weekLabel(week.starts_on),
    value: week.repeat_sales_minor,
    display: money(amount(week.repeat_sales_minor)),
    note: money(amount(week.cost_minor)),
  }));
  const back = report.members ? Math.round((report.returning_members / report.members) * 100) : 0;
  return (
    <section aria-label="How rewards are doing" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem]" data-testid="reward-results">
      <div className="p-6 md:p-8">
        <TrendChart points={points} label="Sales to returning customers each week, last 12 weeks" className="text-chart-1 mt-6 h-32 cursor-crosshair md:h-40">
          {(week) => (
            <div>
              <h2 className="text-vault-muted text-sm">
                {week ? `Returning customers, week of ${week.label}` : "Sales to returning customers in 30 days"}
              </h2>
              <RollingMoney
                testId="repeat-sales"
                amount={{ amountMinor: String(week?.value ?? month.repeat_sales.amount_minor), currency }}
                className="mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]"
              />
              <p className="text-vault-muted mt-3 text-sm">{week ? `Rewards used that week: ${week.note}` : headline(month)}</p>
            </div>
          )}
        </TrendChart>
        <div className="text-vault-muted mt-3 flex justify-between text-xs">
          <span>{points[0]?.label}</span>
          <span>This week</span>
        </div>
      </div>
      <dl className="grid border-t border-white/12 max-sm:divide-y sm:grid-cols-2 xl:grid-cols-4 xl:divide-x [&>*]:border-white/12">
        <Figure label="Rewards used" value={shortMoney(month.cost)} note="What they cost you in 30 days" />
        <Figure label="Card fees saved" value={shortMoney(month.fees_saved)} note="When they paid from a balance" />
        <Figure label="Came back" value={`${back}%`} note={`${report.returning_members} of ${report.members} customers`} />
        <Figure label="Set aside" value={shortMoney(outstanding)} note="Earned and not used yet" />
      </dl>
      {report.unclaimed > 0 && (
        <p className="text-vault-muted border-t border-white/12 px-6 py-4 text-sm text-pretty md:px-8" data-testid="unclaimed">
          {report.unclaimed === 1 ? "1 more purchase was" : `${report.unclaimed} more purchases were`} paid by card without an account, and the reward not kept yet. It costs you nothing until it is.
        </p>
      )}
    </section>
  );
}

function headline({ repeat_sales, cost }: RewardsReport["last_30_days"]): string {
  if (repeat_sales.amount_minor === 0) return "Your first returning customer shows up here.";
  if (cost.amount_minor === 0) return "No rewards used yet.";
  return `${shortMoney({ ...repeat_sales, amount_minor: Math.round(repeat_sales.amount_minor / cost.amount_minor) * 100 })} for every ${shortMoney({ ...cost, amount_minor: 100 })} of rewards.`;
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
