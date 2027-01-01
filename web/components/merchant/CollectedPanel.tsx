"use client";

import { useState } from "react";
import { TrendChart } from "@/components/charts/TrendChart";
import { RollingMoney } from "@/components/motion/RollingMoney";
import type { Order } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { collectedByDay, dayLabel, inTab, isPaid, type SoldDay } from "@/lib/merchant/orders";

const RANGES = [7, 14, 30] as const;

// The money taken, day by day, with the three figures a shop checks next. One panel instead of a row of boxes.
export function CollectedPanel({ orders, more, now, sold }: { orders: Order[]; more: boolean; now: number; sold?: { currency: string; days: SoldDay[] } | null }) {
  const currencies = [...new Set(orders.map((order) => order.currency))];
  const [currency, setCurrency] = useState(currencies[0] ?? "usd");
  const [range, setRange] = useState<(typeof RANGES)[number]>(14);

  const collected = collectedByDay(orders, currency, range, now, more, sold?.currency === currency ? sold.days : null);
  const points = collected.days.map((day) => ({ label: dayLabel(day.start), value: day.minor, display: restMoney(day.minor, currency), note: String(day.orders) }));
  const mine = orders.filter((order) => order.currency === currency);
  const paid = mine.filter(isPaid);
  const waiting = mine.filter((order) => inTab(order, "waiting"));
  const total = (list: Order[]) => list.reduce((sum, order) => sum + Number(order.amount), 0);

  return (
    <section aria-label="Money collected" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[1.75rem] lg:grid lg:grid-cols-[minmax(0,1fr)_15rem]">
      <div className="min-w-0 p-6 md:px-8 md:py-7">
        <TrendChart key={`${range}${currency}`} points={points} label={`Collected each day, last ${range} days`} className="text-chart-1 mt-6 h-28 cursor-crosshair md:h-36">
          {(day) => (
            <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-4">
              <div>
                <h2 className="text-vault-muted text-sm">{day ? `Collected on ${day.label}` : `Collected in ${range} days`}</h2>
                <RollingMoney
                  testId="collected"
                  amount={{ amountMinor: String(day?.value ?? collected.minor), currency: currency.toUpperCase() }}
                  className="mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]"
                />
                <p className="text-vault-muted mt-3 text-sm">
                  {day ? ordersText(Number(day.note)) : <Change now={collected.minor} before={collected.previousMinor} currency={currency} range={range} orders={collected.orders} refunded={collected.refunded} />}
                </p>
              </div>
              <div className="flex flex-wrap gap-2">
                {currencies.length > 1 && (
                  <Pills label="Currency" options={currencies.map((c) => [c, c.toUpperCase()])} value={currency} onChange={setCurrency} />
                )}
                <Pills label="Range" options={RANGES.map((r) => [r, `${r} days`])} value={range} onChange={setRange} />
              </div>
            </div>
          )}
        </TrendChart>
        <div className="text-vault-muted mt-3 flex flex-wrap justify-between gap-x-3 text-xs">
          <span>{points[0].label}</span>
          {!collected.complete && <span>Counted from your latest {orders.length} orders</span>}
          <span>Today</span>
        </div>
      </div>
      <dl className="grid border-white/12 max-lg:border-t max-sm:divide-y sm:max-lg:grid-cols-3 sm:max-lg:divide-x lg:content-center lg:divide-y lg:border-l [&>*]:border-white/12">
        <Figure label="Awaiting payment" value={restMoney(total(waiting), currency)} note={ordersText(waiting.length)} />
        <Figure label="Average paid order" value={paid.length ? restMoney(Math.round(total(paid) / paid.length), currency) : "None yet"} note={`${ordersText(paid.length)} paid`} />
        <Figure label="Paid rate" value={mine.length ? `${Math.round((paid.length / mine.length) * 100)}%` : "None yet"} note={more ? `Of your latest ${mine.length} orders` : "Of all orders"} />
      </dl>
    </section>
  );
}

const ordersText = (count: number) => (count === 0 ? "No orders" : `${count} order${count === 1 ? "" : "s"}`);

function Change({ now, before, currency, range, orders, refunded }: { now: number; before: number | null; currency: string; range: number; orders: number; refunded: number }) {
  const count = `${orders} paid order${orders === 1 ? "" : "s"}${refunded > 0 ? `, ${restMoney(refunded, currency)} refunded since` : ""}`;
  if (!before) return count;
  const percent = Math.round(((now - before) / before) * 100);
  // From a small start a percentage only sounds dramatic, so say what it grew from.
  const change = percent === 0 ? "Level with" : percent > 200 ? `Up from ${restMoney(before, currency)} in` : `${Math.abs(percent)}% ${percent > 0 ? "up on" : "down on"}`;
  return (
    <>
      <span className="text-vault-foreground font-medium">{change}</span> the {range} days before. {count}.
    </>
  );
}

function Figure({ label, value, note }: { label: string; value: string; note: string }) {
  return (
    <div className="px-6 py-4 max-sm:flex max-sm:items-baseline max-sm:justify-between max-sm:gap-4">
      <dt className="text-vault-muted text-sm">{label}</dt>
      <dd className="max-sm:text-right">
        <span className="tabular block text-xl font-semibold tracking-tight sm:mt-1 sm:text-2xl">{value}</span>
        <span className="text-vault-muted text-xs">{note}</span>
      </dd>
    </div>
  );
}

function Pills<T extends string | number>({ label, options, value, onChange }: { label: string; options: [T, string][]; value: T; onChange: (value: T) => void }) {
  return (
    <div role="group" aria-label={label} className="flex rounded-full bg-white/7 p-1 big-text:flex-wrap big-text:rounded-2xl">
      {options.map(([id, text]) => (
        <button
          key={id}
          type="button"
          aria-pressed={value === id}
          onClick={() => onChange(id)}
          className="pressable text-vault-muted hover:text-vault-foreground h-8 rounded-full px-3 text-sm font-medium whitespace-nowrap outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50 aria-pressed:bg-vault-foreground aria-pressed:text-(--vault)"
        >
          {text}
        </button>
      ))}
    </div>
  );
}
