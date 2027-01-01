"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { money, shortMoney } from "@/lib/billing/plans";
import type { Usage } from "@/lib/billing/types";
import { cn } from "@/lib/utils";

type Day = { date: string; payments: number; volume: number };

const count = (n: number) => n.toLocaleString("en-US");
const shortDay = (date: string) =>
  new Date(`${date}T00:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
const payments = (n: number) => `${count(n)} payment${n === 1 ? "" : "s"}`;

// This period's payments: how many of the included ones are used, and the days they came on.
export function UsageCard({ usage, days, overagePrice }: { usage: Usage; days: Day[]; overagePrice: string }) {
  const { included_payments: included, volume } = usage;
  const share = included ? Math.min(1, usage.payments / included) : 0;
  const over = usage.overage_payments > 0;
  const points = days.map((d) => ({
    label: shortDay(d.date),
    value: d.payments,
    display: payments(d.payments),
    note: money({ amount_minor: d.volume, currency: volume.currency }),
  }));
  return (
    <Card>
      <CardHeader>
        <CardTitle>
          <h2>Usage</h2>
        </CardTitle>
        <CardDescription>
          {shortDay(usage.from.slice(0, 10))} to {shortDay(usage.to.slice(0, 10))}
        </CardDescription>
      </CardHeader>
      <CardContent className="grid flex-1 content-between gap-6">
        {usage.payments > 0 && days.length > 1 ? (
          <TrendChart points={points} label="Payments each day" className="text-primary h-28">
            {(point) => (
              <Figure
                value={point ? point.value : usage.payments}
                caption={point ? `on ${point.label}, ${point.note}` : undefined}
                included={point ? null : included}
              />
            )}
          </TrendChart>
        ) : (
          <Figure value={usage.payments} included={included} />
        )}
        {included !== null && (
          <div className="grid gap-2">
            <div
              role="meter"
              aria-label="Included payments used"
              aria-valuemin={0}
              aria-valuemax={included}
              aria-valuenow={Math.min(usage.payments, included)}
              aria-valuetext={`${count(usage.payments)} of ${count(included)}`}
              className="bg-muted h-2 overflow-clip rounded-full"
            >
              <div className={cn("h-full rounded-full", over ? "bg-warning" : "bg-primary")} style={{ width: `${share * 100}%` }} />
            </div>
            <p className="text-muted-foreground text-sm">
              {over
                ? `${payments(usage.overage_payments)} over, ${money(usage.overage_amount)} on your next invoice.`
                : `${payments(included - usage.payments)} left. After that, each one is ${overagePrice}. We never stop a payment.`}
            </p>
          </div>
        )}
        <dl className="grid grid-cols-2 gap-4 border-t pt-5">
          <div>
            <dt className="text-muted-foreground text-sm">Sales</dt>
            <dd className="tabular mt-1 text-xl font-semibold">{shortMoney(volume)}</dd>
          </div>
          <div>
            <dt className="text-muted-foreground text-sm">Fees paid</dt>
            <dd className="tabular mt-1 text-xl font-semibold">{shortMoney(usage.fees)}</dd>
          </div>
        </dl>
      </CardContent>
    </Card>
  );
}

function Figure({ value, caption, included }: { value: number; caption?: string; included: number | null }) {
  return (
    <div className="flex flex-wrap items-baseline justify-between gap-x-6">
      <p>
        <span className="tabular text-[2.75rem] leading-none font-semibold tracking-[-0.045em]" data-testid="usage-payments">
          {count(value)}
        </span>{" "}
        <span className="text-muted-foreground ml-1 text-sm">{caption ?? (value === 1 ? "payment" : "payments")}</span>
      </p>
      {included !== null && <p className="text-muted-foreground tabular text-sm">{count(included)} included</p>}
    </div>
  );
}
