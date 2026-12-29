"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { restMoney } from "@/lib/merchant/format";
import { moment } from "@/lib/store/times";
import type { QueueOrder } from "@/lib/store/types";
import { TillError, tillFetch } from "@/lib/till/browser";

type Props = { shop: string; now: number; zone: string; maySell: boolean; mayRefund: boolean; onBack: (order: QueueOrder) => void };
type Page = { data: QueueOrder[]; has_more: boolean };

const OUTCOME = (order: QueueOrder) => (order.state === "collected" ? "Picked up" : order.cancelled_by === "customer" ? "Cancelled by the customer" : "Cancelled by you");

// Handed over or cancelled, latest first. Handed over by mistake? It can go back on the shelf.
export function FinishedOrders({ shop, now, zone, maySell, mayRefund, onBack }: Props) {
  const [orders, setOrders] = useState<QueueOrder[] | null>(null);
  const [more, setMore] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const read = (after?: string) =>
    tillFetch<Page>(shop, `/orders/closed${after ? `?after=${after}` : ""}`).then(
      ({ data, has_more }) => {
        setOrders((known) => (after ? [...(known ?? []), ...data] : data));
        setMore(has_more);
        setProblem(null);
      },
      (error) => setProblem(error instanceof TillError ? error.message : "Something went wrong."),
    );
  useEffect(() => {
    void read();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once, when it is opened
  }, []);
  if (problem) return <p className="text-destructive px-4 py-3 text-sm">{problem}</p>;
  if (!orders) return <Skeleton className="mt-3 h-40 rounded-3xl" />;
  if (orders.length === 0) return <p className="text-muted-foreground px-4 py-3 text-sm">None yet.</p>;
  return (
    <div className="mt-3 space-y-3">
      <ul className="surface divide-y overflow-hidden">
        {orders.map((order) => (
          <li key={order.id} className="flex flex-wrap items-center gap-x-4 gap-y-1 px-5 py-3">
            <span className="font-display tabular w-14 text-xl">{order.number}</span>
            <span className="min-w-0 flex-1 basis-40">
              <span className="block truncate font-medium">{order.customer}</span>
              <span className="text-muted-foreground block text-sm">
                {OUTCOME(order)}
                {order.closed && `, ${moment(order.closed * 1000, zone, now * 1000)}`}
              </span>
            </span>
            <span className="tabular text-sm">{restMoney(order.total, order.currency)}</span>
            {mayRefund && (
              <Button asChild variant="ghost" size="sm">
                <Link href={`/dashboard/orders/${order.order}`} aria-label={`Payment for ${order.number}`}>
                  Payment
                </Link>
              </Button>
            )}
            {maySell && order.state === "collected" && (
              <Button
                variant="ghost"
                size="sm"
                aria-label={`${order.number} was not picked up`}
                onClick={() => {
                  setOrders(orders.filter(({ id }) => id !== order.id));
                  onBack(order);
                }}
              >
                Not picked up
              </Button>
            )}
          </li>
        ))}
      </ul>
      {more && (
        <Button variant="outline" onClick={() => void read(orders.at(-1)?.id)}>
          Show more
        </Button>
      )}
    </div>
  );
}
