"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { AMOUNT, Figure, Figures, Stage } from "@/components/merchant/Stage";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { money, shortMoney } from "@/lib/billing/plans";
import { plural } from "@/lib/merchant/format";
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
    note: plural(week.payments, "payment"),
  }));
  const paying = people.active === 1 ? "1 person pays" : `${people.active.toLocaleString("en-US")} people pay`;
  return (
    <Stage aria-label="How subscriptions are doing" data-testid="subscription-results">
      <div className="p-6 md:p-8">
        <TrendChart points={points} label="Taken from subscriptions each week, last 12 weeks" className="text-chart-1 mt-7 h-32 cursor-crosshair md:h-44">
          {(week) => (
            <div>
              <h2 className="text-vault-muted text-sm">{week ? `Taken in the week of ${week.label}` : "Coming in every month"}</h2>
              <RollingMoney
                testId="monthly-income"
                amount={{ amountMinor: String(week?.value ?? monthly.amount_minor), currency }}
                className={AMOUNT}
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
      <Figures>
        <Figure label="Taken" value={shortMoney(month.taken)} note="In 30 days, before fees" />
        <Figure label="Joined" value={String(month.joined)} note="In 30 days" />
        <Figure label="Left" value={String(month.left)} note="In 30 days" />
        <Figure label="Saved by trying again" value={shortMoney(month.recovered)} note="Failed at first, paid later" />
        {month.used > 0 && <Figure label="Used at the counter" value={String(month.used)} note="In 30 days" />}
      </Figures>
    </Stage>
  );
}
