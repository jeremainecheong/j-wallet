"use client";

import { useDeferredValue, useState } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Search } from "@/components/icons";
import { Records } from "./Records";
import { StatusBadge } from "@/components/StatusBadge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import type { Order } from "@/lib/merchant/api";
import { restMoney, shortId } from "@/lib/merchant/format";
import { inTab, matchesOrder, ORDER_TABS, timeAgo, type OrderTab } from "@/lib/merchant/orders";
import { orderStatus } from "@/lib/merchant/words";

const STEP = 25;

export function OrderList({ orders, more, now, initialSearch, first }: { orders: Order[]; more: boolean; now: number; initialSearch: string; first?: React.ReactNode }) {
  const [tab, setTab] = useState<OrderTab>("all");
  const [search, setSearch] = useState(initialSearch);
  const [limit, setLimit] = useState(STEP);
  const query = useDeferredValue(search);
  const found = orders.filter((order) => matchesOrder(order, query));
  const shown = found.filter((order) => inTab(order, tab));

  if (orders.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center" style={{ "--i": 1 } as React.CSSProperties}>
        <ArtIcon name="receipt" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Your first order starts here</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">Say what it costs, send the buyer the link, and watch it turn paid. It is a test, so no real money moves.</p>
        {first && <div className="mt-6">{first}</div>}
      </div>
    );
  }

  return (
    <section aria-label="Orders" className="rise-in space-y-4" style={{ "--i": 1 } as React.CSSProperties}>
      <div className="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
        <div role="group" aria-label="Show" className="-mx-4 flex gap-2 overflow-x-auto px-4 py-1 [scrollbar-width:none] md:mx-0 md:px-0">
          {ORDER_TABS.map(({ id, label }) => (
            <button
              key={id}
              type="button"
              aria-pressed={tab === id}
              onClick={() => {
                setTab(id);
                setLimit(STEP);
              }}
              className="pressable bg-foreground/6 hover:bg-foreground/10 aria-pressed:bg-foreground aria-pressed:text-background focus-visible:ring-ring/50 flex h-9 shrink-0 items-center gap-2 rounded-full px-4 text-sm font-medium outline-none focus-visible:ring-[3px]"
            >
              {label}
              <span className="tabular opacity-60">{found.filter((order) => inTab(order, id)).length}</span>
            </button>
          ))}
        </div>
        <div className="relative lg:w-80">
          <Search className="text-muted-foreground pointer-events-none absolute top-1/2 left-4 size-4.5 -translate-y-1/2" aria-hidden />
          <Input
            type="search"
            value={search}
            onChange={(event) => {
              setSearch(event.target.value);
              setLimit(STEP);
            }}
            placeholder="Reference or amount"
            aria-label="Search orders"
            className="bg-card h-11 rounded-full pr-4 pl-11"
          />
        </div>
      </div>
      <p role="status" className="sr-only">
        {query || tab !== "all" ? `${shown.length} found` : ""}
      </p>
      {shown.length === 0 ? (
        <div className="surface flex flex-col items-center px-6 py-12 text-center">
          <ArtIcon name="lost" className="mb-3 size-28" />
          <p className="font-medium">No orders match</p>
          <p className="text-muted-foreground mt-1 text-sm">{more ? `This looks through your latest ${orders.length} orders.` : "Try other words, or show all orders."}</p>
          <Button
            variant="outline"
            className="mt-5"
            onClick={() => {
              setSearch("");
              setTab("all");
            }}
          >
            Show all orders
          </Button>
        </div>
      ) : (
        <div className="surface overflow-hidden">
          <Records
            what="Order"
            rows={shown.slice(0, limit).map((order) => {
              const { status, label } = orderStatus(order);
              return {
                id: order.id,
                href: `/dashboard/orders/${order.id}`,
                name: order.merchant_reference || `Order ${shortId(order.id)}`,
                note: inTab(order, "refunded") && !order.refunded ? `${restMoney(order.amount_refunded, order.currency)} refunded` : order.intent === "authorize" && inTab(order, "waiting") ? "Charged later" : undefined,
                status: <StatusBadge status={status} label={label} />,
                when: timeAgo(order.created, now),
                amount: restMoney(order.amount, order.currency),
              };
            })}
          />
          {shown.length > limit && (
            <div className="border-t p-3 text-center">
              <Button variant="ghost" onClick={() => setLimit((now) => now + STEP)}>
                Show {Math.min(STEP, shown.length - limit)} more
              </Button>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
