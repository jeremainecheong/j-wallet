import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { CheckoutLink, OrderActions, RefundDialog } from "@/components/merchant/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { Can } from "@/components/team/Can";
import { StatusBadge } from "@/components/StatusBadge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { MerchantApiError, merchantApi, type CardPayment, type List, type Order, type Refund } from "@/lib/merchant/api";
import { restMoney, unixTime } from "@/lib/merchant/format";

type Params = Promise<{ id: string }>;

export default function OrderPage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard">
          <ChevronLeft /> Orders
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
        <WithMerchant>{() => OrderDetail({ params })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function optional<T>(load: Promise<T>): Promise<T | null> {
  try {
    return await load;
  } catch (error) {
    if (error instanceof MerchantApiError && error.status === 404) return null;
    throw error;
  }
}

async function OrderDetail({ params }: { params: Params }) {
  const { id } = await params;
  const path = `/v1/orders/${encodeURIComponent(id)}`;
  const order = await optional(merchantApi<Order>(path));
  if (!order) {
    return (
      <Card>
        <CardHeader>
          <CardTitle>Order not found</CardTitle>
          <CardDescription>No order with id {id} belongs to this merchant.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const [card, refunds] = await Promise.all([
    optional(merchantApi<CardPayment>(`${path}/card_payment`)),
    order.payment ? optional(merchantApi<List<Refund>>(`${path}/refunds`)) : Promise.resolve(null),
  ]);
  const refunded = (refunds?.data ?? [])
    .filter((r) => r.status !== "failed")
    .reduce((total, r) => total + BigInt(r.amount), BigInt(0));
  const remaining = BigInt(order.amount) - refunded;
  const authorized = card?.status === "authorized";

  return (
    <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_22rem]">
      <div className="min-w-0 space-y-6">
        <Card>
          <CardHeader>
            <CardDescription>{order.merchant_reference || "Order"}</CardDescription>
            <CardTitle className="tabular flex items-center gap-3 text-3xl font-semibold">
              {restMoney(order.amount, order.currency)} <StatusBadge status={order.status} />
            </CardTitle>
            <CardAction className="flex gap-2">
              {order.status === "completed" && remaining > BigInt(0) && (
                <Can permission="payments.manage">
                  <RefundDialog orderId={order.id} currency={order.currency} remaining={restMoney(remaining.toString(), order.currency)} />
                </Can>
              )}
            </CardAction>
          </CardHeader>
          <CardContent className="space-y-6">
            {order.status === "created" && (
              <div className="space-y-2">
                <p className="text-sm font-medium">Checkout link</p>
                <CheckoutLink orderId={order.id} />
              </div>
            )}
            {authorized && order.intent === "authorize" && (
              <div className="space-y-2">
                <p className="text-sm font-medium">The card is authorized. Capture to take the money, or void to release it.</p>
                <Can permission="payments.manage">
                  <OrderActions orderId={order.id} canCapture canVoid />
                </Can>
              </div>
            )}
            <dl className="grid gap-x-6 gap-y-3 text-sm sm:grid-cols-2">
              <Field label="Order id" mono>
                {order.id}
              </Field>
              <Field label="Intent">{order.intent === "authorize" ? "Authorize, capture later" : "Capture at payment"}</Field>
              <Field label="Created">{unixTime(order.created)}</Field>
              <Field label="Payment" mono>
                {order.payment ?? "—"}
              </Field>
              {order.payment_link && (
                <Field label="Bought from">
                  <Link href={`/dashboard/links/${order.payment_link}`} className="underline underline-offset-4">
                    {order.merchant_reference || "Payment link"}
                  </Link>
                </Field>
              )}
            </dl>
          </CardContent>
        </Card>

        {refunds && (
          <Card className="pb-0">
            <CardHeader>
              <CardTitle>Refunds</CardTitle>
              <CardDescription>
                {restMoney(refunded.toString(), order.currency)} refunded, {restMoney(remaining.toString(), order.currency)} left.
              </CardDescription>
            </CardHeader>
            {refunds.data.length === 0 ? (
              <CardContent className="text-muted-foreground pb-6 text-sm">No refunds.</CardContent>
            ) : (
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead className="pl-6">Refund</TableHead>
                    <TableHead>Amount</TableHead>
                    <TableHead>Status</TableHead>
                    <TableHead>Reason</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {refunds.data.map((refund) => (
                    <TableRow key={refund.id}>
                      <TableCell className="pl-6 font-mono text-xs">{refund.id}</TableCell>
                      <TableCell className="tabular">{restMoney(refund.amount, refund.currency)}</TableCell>
                      <TableCell>
                        <StatusBadge status={refund.status} />
                      </TableCell>
                      <TableCell className="text-muted-foreground">{refund.failure_reason ?? refund.reason ?? "—"}</TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            )}
          </Card>
        )}
      </div>

      <Card>
        <CardHeader>
          <CardTitle>Card payment</CardTitle>
          <CardDescription>{card ? "The latest card attempt for this order." : "No card attempt. The buyer paid by wallet or has not paid."}</CardDescription>
        </CardHeader>
        {card && (
          <CardContent>
            <dl className="grid gap-3 text-sm">
              <Field label="Status">
                <StatusBadge status={card.status} />
              </Field>
              <Field label="Amount">{restMoney(card.amount, card.currency)}</Field>
              <Field label="Capture">{card.capture_method}</Field>
              <Field label="Attempt" mono>
                {card.id}
              </Field>
              <Field label="PaymentIntent" mono>
                {card.payment_intent ?? "—"}
              </Field>
              {card.failure_message && <Field label="Failure">{card.failure_message}</Field>}
            </dl>
          </CardContent>
        )}
      </Card>
    </div>
  );
}

function Field({ label, mono, children }: { label: string; mono?: boolean; children: React.ReactNode }) {
  return (
    <div className="min-w-0 space-y-1">
      <dt className="text-muted-foreground text-xs">{label}</dt>
      <dd className={mono ? "truncate font-mono text-xs" : undefined}>{children}</dd>
    </div>
  );
}
