import Link from "next/link";
import { Suspense } from "react";
import { ArrowRight, CircleDollarSign, Clock, ShoppingCart, TrendingUp } from "@/components/icons";
import { AccountBanner } from "@/components/merchant/AccountBanner";
import { NewOrderDialog } from "@/components/merchant/forms";
import { WithMerchant } from "@/components/merchant/guard";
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
      <PageHeader title="Orders" description="Everything buyers owe you or have paid. Create an order to get a checkout link." actions={<NewOrderDialog />} />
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
      <Card className="grid grid-cols-2 gap-0 py-0 lg:grid-cols-4">
        <Stat icon={CircleDollarSign} label="Collected" value={restMoney(sum(completed), currency)} hint={`${completed.length} paid orders`} />
        <Stat icon={Clock} label="Awaiting payment" value={String(open.length)} hint={restMoney(sum(open.filter((o) => o.currency === currency)), currency)} />
        <Stat icon={ShoppingCart} label="Orders" value={String(orders.length)} hint={page.has_more ? "Most recent 100" : "All orders"} />
        <Stat
          icon={TrendingUp}
          label="Paid rate"
          value={orders.length ? `${Math.round((completed.length / orders.length) * 100)}%` : "—"}
          hint="Completed of all orders"
        />
      </Card>
      <Card className="py-0">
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

function Stat({ icon: Icon, label, value, hint }: { icon: React.ElementType; label: string; value: string; hint: string }) {
  return (
    <div className="space-y-1.5 border-b p-5 odd:border-r [&:nth-child(n+3)]:border-b-0 lg:border-r lg:border-b-0 lg:last:border-r-0">
      <div className="text-muted-foreground flex items-center gap-2 text-sm">
        <Icon className="size-4" aria-hidden />
        {label}
      </div>
      <div className="tabular text-2xl font-semibold tracking-tight">{value}</div>
      <p className="text-muted-foreground text-xs">{hint}</p>
    </div>
  );
}

function OrdersSkeleton() {
  return (
    <div className="space-y-6" aria-busy="true">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton key={i} className="h-24 rounded-xl" />
        ))}
      </div>
      <Skeleton className="h-96 rounded-xl" />
    </div>
  );
}
