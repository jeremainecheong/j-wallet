import Link from "next/link";
import { Suspense } from "react";
import { ArrowRight, CircleDollarSign, Clock, ShoppingCart, TrendingUp } from "@/components/icons";
import { AccountBanner } from "@/components/merchant/AccountBanner";
import { NewOrderDialog } from "@/components/merchant/forms";
import { CountUpMoney } from "@/components/motion/CountUpMoney";
import { WithMerchant } from "@/components/merchant/guard";
import { Can } from "@/components/team/Can";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Card, CardContent } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { merchantApi, type List, type Order } from "@/lib/merchant/api";
import { restMoney, shortId, unixTime } from "@/lib/merchant/format";

export default function OrdersPage() {
  return (
    <>
      <PageHeader title="Orders" description="Everything buyers owe you or have paid. Create an order to get a checkout link." actions={<Can permission="payments.manage"><NewOrderDialog /></Can>} />
      <Suspense fallback={null}>
        <AccountBanner />
      </Suspense>
      <Suspense fallback={<OrdersSkeleton />}>
        <WithMerchant>{() => Orders()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Orders() {
  const page = await merchantApi<List<Order>>("/v1/orders?limit=100");
  const orders = page.data;
  const currency = orders[0]?.currency ?? "usd";
  const sameCurrency = orders.filter((o) => o.currency === currency);
  const sum = (list: Order[]) => list.reduce((total, o) => total + BigInt(o.amount), BigInt(0)).toString();
  const completed = sameCurrency.filter((o) => o.status === "completed");
  const open = orders.filter((o) => o.status === "created" || o.status === "approved");

  return (
    <>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <div className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-3xl p-6 sm:col-span-2 lg:row-span-2">
          <div className="text-vault-muted flex items-center gap-2 text-sm">
            <CircleDollarSign className="text-gold size-4" aria-hidden />
            Collected
          </div>
          <div className="tabular mt-3 text-[2.6rem] leading-none font-semibold tracking-tight">
            <CountUpMoney amount={Number(sum(completed))} currency={currency} />
          </div>
          <p className="text-vault-muted mt-2 text-sm">{completed.length} paid orders</p>
          <OrderBars orders={orders} />
        </div>
        <Stat icon={Clock} label="Awaiting payment" value={String(open.length)} hint={restMoney(sum(open.filter((o) => o.currency === currency)), currency)} i={1} />
        <Stat icon={ShoppingCart} label="Orders" value={String(orders.length)} hint={page.has_more ? "Most recent 100" : "All orders"} i={2} />
        <Stat
          icon={TrendingUp}
          label="Paid rate"
          value={orders.length ? `${Math.round((completed.length / orders.length) * 100)}%` : "—"}
          hint="Completed of all orders"
          i={3}
          meter={orders.length ? completed.length / orders.length : 0}
        />
        <Stat icon={ArrowRight} label="Latest order" value={orders[0] ? restMoney(orders[0].amount, orders[0].currency) : "—"} hint={orders[0] ? unixTime(orders[0].created) : "None yet"} i={4} />
      </div>
      <Card className="rise-in py-0" style={{ "--i": 5 } as React.CSSProperties}>
        {orders.length === 0 ? (
          <CardContent className="text-muted-foreground py-16 text-center text-sm">No orders yet. Create one to get a checkout link.</CardContent>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead className="pl-6">Order</TableHead>
                <TableHead>Status</TableHead>
                <TableHead className="hidden md:table-cell">Created</TableHead>
                <TableHead className="text-right">Amount</TableHead>
                <TableHead className="w-10" />
              </TableRow>
            </TableHeader>
            <TableBody>
              {orders.map((order) => (
                <TableRow key={order.id} className="group">
                  <TableCell className="pl-6">
                    <Link
                      href={`/dashboard/orders/${order.id}`}
                      className={order.merchant_reference ? "font-medium hover:underline" : "font-mono text-[13px] hover:underline"}
                    >
                      {order.merchant_reference || shortId(order.id)}
                    </Link>
                    {order.merchant_reference && <div className="text-muted-foreground font-mono text-xs">{shortId(order.id)}</div>}
                  </TableCell>
                  <TableCell>
                    <span className="flex flex-wrap items-center gap-1.5">
                      <StatusBadge status={order.status} />
                      {order.intent !== "capture" && (
                        <span className="text-muted-foreground text-xs capitalize">{order.intent}</span>
                      )}
                    </span>
                  </TableCell>
                  <TableCell className="text-muted-foreground hidden md:table-cell">{unixTime(order.created)}</TableCell>
                  <TableCell className="tabular text-right font-medium">{restMoney(order.amount, order.currency)}</TableCell>
                  <TableCell>
                    <Link href={`/dashboard/orders/${order.id}`} aria-label={`Open order ${order.merchant_reference || order.id}`}>
                      <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5" />
                    </Link>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </Card>
    </>
  );
}

function Stat({
  icon: Icon,
  label,
  value,
  hint,
  i,
  meter,
}: {
  icon: React.ElementType;
  label: string;
  value: string;
  hint: string;
  i: number;
  meter?: number;
}) {
  return (
    <div className="bg-card rise-in border-border/70 relative space-y-1.5 overflow-hidden rounded-3xl border p-5" style={{ "--i": i } as React.CSSProperties}>
      <div className="text-muted-foreground flex items-center gap-2 text-sm">
        <Icon className="text-gold-ink size-4" aria-hidden />
        {label}
      </div>
      <div className="tabular text-[1.75rem] leading-tight font-semibold tracking-tight">{value}</div>
      <p className="text-muted-foreground truncate text-xs">{hint}</p>
      {meter !== undefined && (
        <div className="bg-muted mt-3 h-1.5 overflow-hidden rounded-full" aria-hidden>
          <div className="bg-primary h-full rounded-full" style={{ width: `${Math.round(meter * 100)}%` }} />
        </div>
      )}
    </div>
  );
}

// The latest orders as bars, oldest on the left; paid ones in gold.
function OrderBars({ orders }: { orders: Order[] }) {
  const recent = orders.slice(0, 16).reverse();
  if (recent.length === 0) return null;
  const max = recent.reduce((m, o) => (Number(o.amount) > m ? Number(o.amount) : m), 1);
  return (
    <div className="mt-8 flex h-28 items-end gap-1.5" aria-hidden>
      {recent.map((o) => (
        <div
          key={o.id}
          className={o.status === "completed" ? "bg-gold flex-1 rounded-t-md" : "flex-1 rounded-t-md bg-white/15"}
          style={{ height: `${Math.max(8, (Number(o.amount) / max) * 100)}%` }}
          title={restMoney(o.amount, o.currency)}
        />
      ))}
    </div>
  );
}

function OrdersSkeleton() {
  return (
    <div className="space-y-6" aria-busy="true">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton key={i} className="h-28 rounded-3xl" />
        ))}
      </div>
      <Skeleton className="h-96 rounded-3xl" />
    </div>
  );
}
