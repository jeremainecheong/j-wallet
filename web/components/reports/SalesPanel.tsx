"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { restMoney } from "@/lib/merchant/format";
import { rangeText } from "@/lib/reports/days";
import type { Period } from "@/lib/reports/period";
import type { Keyed, SalesReport } from "@/lib/reports/types";
import { bucketText, change, ordersText } from "@/lib/reports/view";

// What was sold, over time, on top of the same stretch before.
export function SalesPanel({ report, times, earlier, period }: { report: SalesReport; times: Keyed[]; earlier: Keyed[]; period: Period }) {
  const { totals, before, currency, bucket } = report;
  const money = (amount: number) => restMoney(amount, currency);
  const points = times.map((time, i) => ({
    label: bucketText(bucket, time.key, true),
    value: time.sales,
    display: money(time.sales),
    note: [ordersText(time.orders), earlier[i] && `${bucket === "hour" ? "before" : bucketText(bucket, earlier[i].key)}: ${money(earlier[i].sales)}`].filter(Boolean).join(", "),
  }));
  const average = (of: { sales: number; orders: number }) => (of.orders ? Math.round(of.sales / of.orders) : 0);
  const [strong, rest] = before ? change(totals.sales, before.totals.sales, currency, period.than) : ["", ""];

  return (
    <section aria-label="Sales" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem]">
      <div className="p-6 md:p-8">
        <TrendChart points={points} before={earlier.map((time) => time.sales)} label={`Sales ${period.label}`} className="text-gold mt-6 h-36 cursor-crosshair md:h-48">
          {(point) => (
            <div>
              <h2 className="text-vault-muted text-sm">{point ? `Sales ${bucket === "hour" ? "from " : bucket === "month" ? "in " : bucket === "day" ? "on " : ""}${point.label}` : `Sales ${period.label}`}</h2>
              <RollingMoney testId="sales" amount={{ amountMinor: String(point?.value ?? totals.sales), currency: currency.toUpperCase() }} className="mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]" />
              <p className="text-vault-muted mt-3 min-h-5 text-sm">
                {point ? (
                  point.note
                ) : before ? (
                  <>
                    <span className="text-vault-foreground font-medium">{strong}</span> {rest}.
                  </>
                ) : (
                  rangeText(report.from, report.to, report.today)
                )}
              </p>
            </div>
          )}
        </TrendChart>
        <div className="text-vault-muted mt-3 flex flex-wrap items-center justify-between gap-x-4 gap-y-2 text-xs">
          <span>{bucketText(bucket, times[0].key)}</span>
          {before && (
            <span className="flex flex-wrap items-center gap-x-4 gap-y-1 max-sm:order-last max-sm:w-full">
              <Key text={rangeText(report.from, report.to, report.today)} />
              <Key text={rangeText(before.from, before.to, report.today)} broken />
            </span>
          )}
          <span>{bucketText(bucket, times[times.length - 1].key)}</span>
        </div>
      </div>
      <dl className="grid border-t border-white/12 max-sm:divide-y sm:grid-cols-3 sm:divide-x [&>*]:border-white/12">
        <Figure label="Orders" value={totals.orders.toLocaleString("en-US")} note={before ? `${before.totals.orders.toLocaleString("en-US")} before` : null} />
        <Figure label="Average order" value={totals.orders ? money(average(totals)) : "None yet"} note={before?.totals.orders ? `${money(average(before.totals))} before` : null} />
        <Figure label="You keep" value={money(totals.kept)} note={totals.sales > 0 ? `${Math.round((totals.kept / totals.sales) * 100)}% of sales, after refunds and fees` : "After refunds and fees"} />
      </dl>
    </section>
  );
}

function Key({ text, broken }: { text: string; broken?: boolean }) {
  return (
    <span className="flex items-center gap-2">
      <svg viewBox="0 0 20 4" className="h-1 w-5" aria-hidden>
        <path d="M1 2H19" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeDasharray={broken ? "0.5 5" : undefined} className={broken ? "text-vault-muted" : "text-vault-foreground"} />
      </svg>
      {text}
    </span>
  );
}

function Figure({ label, value, note }: { label: string; value: string; note: string | null }) {
  return (
    <div className="px-6 py-5 max-sm:flex max-sm:items-baseline max-sm:justify-between max-sm:gap-4 md:px-8">
      <dt className="text-vault-muted text-sm">{label}</dt>
      <dd className="max-sm:text-right">
        <span className="tabular block text-xl font-semibold tracking-tight sm:mt-1 sm:text-2xl">{value}</span>
        {note && <span className="text-vault-muted text-xs">{note}</span>}
      </dd>
    </div>
  );
}
