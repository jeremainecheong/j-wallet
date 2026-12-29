"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { GROUPS, plural, sumGroups, type CustomerPage } from "@/lib/merchant/customers";

const weekLabel = (iso: string) => new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

// Are people coming back? Customers week by week, and how many of them had been before.
export function CustomersPanel({ page }: { page: Pick<CustomerPage, "weeks" | "month" | "groups" | "lapsed_days"> }) {
  const { weeks, month, groups, lapsed_days } = page;
  const points = weeks.map((week) => ({
    label: weekLabel(week.starts_on),
    value: week.customers,
    display: plural(week.customers, "customer"),
    note: String(week.returning),
  }));
  const all = sumGroups(groups, "count");
  const back = GROUPS.reduce((sum, name) => sum + (name === "new" ? 0 : (groups[name]?.count ?? 0)), 0);
  return (
    <section aria-label="How many customers come" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem]" data-testid="customers-panel">
      <div className="p-6 md:p-8">
        <TrendChart points={points} label="Customers each week, last 12 weeks" className="mt-6 h-32 cursor-crosshair md:h-40">
          {(week) => (
            <div>
              <h2 className="text-vault-muted text-sm">{week ? `Customers, week of ${week.label}` : "Customers in 30 days"}</h2>
              <p className="tabular mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]" data-testid="customers-month">
                {(week?.value ?? month).toLocaleString("en-US")}
              </p>
              <p className="text-vault-muted mt-3 text-sm">
                {week ? `${week.note} of them had been before` : `${plural(all, "person", "people")} since you started, everyone who paid signed in to jwallet.`}
              </p>
            </div>
          )}
        </TrendChart>
        <div className="text-vault-muted mt-3 flex justify-between text-xs">
          <span>{points[0]?.label}</span>
          <span>This week</span>
        </div>
      </div>
      <dl className="grid border-t border-white/12 max-sm:divide-y sm:grid-cols-3 sm:divide-x [&>*]:border-white/12">
        <Figure label="Came back" value={all ? `${Math.round((back / all) * 100)}%` : "None yet"} note={`${back.toLocaleString("en-US")} of ${plural(all, "customer")}`} />
        <Figure label="Stopped coming" value={sumGroups(groups, "count", "lapsed").toLocaleString("en-US")} note={`No visit in ${lapsed_days} days`} />
        <Figure label="Agreed to hear from you" value={sumGroups(groups, "agreed").toLocaleString("en-US")} note="They say so after paying" />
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
