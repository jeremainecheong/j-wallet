"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { AMOUNT, Figure, Figures, Headline, Stage } from "@/components/merchant/Stage";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { money, shortMoney } from "@/lib/billing/plans";
import { plural } from "@/lib/merchant/format";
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
    <Stage aria-label="How rewards are doing" data-testid="reward-results">
      <div className="p-6 md:p-8">
        <TrendChart points={points} label="Sales to returning customers each week, last 12 weeks" className="text-chart-1 mt-6 h-32 cursor-crosshair md:h-40">
          {(week) => (
            <Headline
              label={week ? `Returning customers, week of ${week.label}` : "Sales to returning customers in 30 days"}
              value={<RollingMoney testId="repeat-sales" amount={{ amountMinor: String(week?.value ?? month.repeat_sales.amount_minor), currency }} className={AMOUNT} />}
              note={week ? `Rewards used that week: ${week.note}` : headline(month)}
            />
          )}
        </TrendChart>
        <div className="text-vault-muted mt-3 flex justify-between text-xs">
          <span>{points[0]?.label}</span>
          <span>This week</span>
        </div>
      </div>
      <Figures>
        <Figure label="Rewards used" value={shortMoney(month.cost)} note="What they cost you in 30 days" />
        <Figure label="Card fees saved" value={shortMoney(month.fees_saved)} note="When they paid from a balance" />
        <Figure label="Came back" value={`${back}%`} note={`${report.returning_members.toLocaleString("en-US")} of ${plural(report.members, "customer")}`} />
        <Figure label="Set aside" value={shortMoney(outstanding)} note="Earned and not used yet" />
      </Figures>
      {report.unclaimed > 0 && (
        <p className="text-vault-muted border-t border-white/12 px-6 py-4 text-sm text-pretty md:px-8" data-testid="unclaimed">
          {report.unclaimed === 1 ? "1 more purchase was" : `${report.unclaimed} more purchases were`} paid by card without an account, and the reward not kept yet. It costs you nothing until it is.
        </p>
      )}
    </Stage>
  );
}

function headline({ repeat_sales, cost }: RewardsReport["last_30_days"]): string {
  if (repeat_sales.amount_minor === 0) return "Your first returning customer shows up here.";
  if (cost.amount_minor === 0) return "No rewards used yet.";
  return `${shortMoney({ ...repeat_sales, amount_minor: Math.round(repeat_sales.amount_minor / cost.amount_minor) * 100 })} for every ${shortMoney({ ...cost, amount_minor: 100 })} of rewards.`;
}
