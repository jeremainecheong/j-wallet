"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { Headline } from "@/components/merchant/Stage";
import { sumGroups, type CustomerPage } from "@/lib/merchant/customers";
import { plural } from "@/lib/merchant/format";

const weekLabel = (iso: string) => new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

// Customers week by week, and how many of them had been before.
export function CustomersPanel({ page }: { page: Pick<CustomerPage, "weeks" | "month" | "groups"> }) {
  const { weeks, month, groups } = page;
  const points = weeks.map((week) => ({
    label: weekLabel(week.starts_on),
    value: week.customers,
    display: plural(week.customers, "customer"),
    note: String(week.returning),
  }));
  const all = sumGroups(groups, "count");
  return (
    <section aria-label="How many customers come" className="rise-in grid items-center gap-x-14 gap-y-6 border-y py-8 md:grid-cols-[minmax(0,1fr)_minmax(0,1.6fr)]" style={{ "--i": 1 } as React.CSSProperties} data-testid="customers-panel">
      <TrendChart points={points} label="Customers each week, last 12 weeks" className="text-primary h-28 cursor-crosshair md:h-32">
        {(week) => (
          <Headline
            label={week ? `Customers, week of ${week.label}` : "Customers in 30 days"}
            value={(week?.value ?? month).toLocaleString("en-US")}
            testId="customers-month"
            note={week ? `${week.note} of them had been before` : `${plural(all, "person", "people")} since you started, everyone who paid signed in to jwallet.`}
          />
        )}
      </TrendChart>
    </section>
  );
}
