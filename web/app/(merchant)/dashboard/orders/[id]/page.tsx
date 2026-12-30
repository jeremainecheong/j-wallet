import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { CheckSale } from "@/components/books/CheckSale";
import { CheckoutLink, OrderActions, RefundDialog } from "@/components/merchant/forms";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { WithMerchant } from "@/components/merchant/guard";
import { Time } from "@/components/Time";
import { Can } from "@/components/team/Can";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type CardPayment, type List, type Order, type Refund } from "@/lib/merchant/api";
import { restMoney, shortId } from "@/lib/merchant/format";
import { inTab } from "@/lib/merchant/orders";
import { percent } from "@/lib/tax";
import { cardStatus, orderStatus, refundReason } from "@/lib/merchant/words";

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
          <CardTitle>
            <h1>Order not found</h1>
          </CardTitle>
          <CardDescription>This business has no such order. Check the link, or look for it in your orders.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const [card, refunds] = await Promise.all([
    optional(merchantApi<CardPayment>(`${path}/card_payment`)),
    order.payment ? optional(merchantApi<List<Refund>>(`${path}/refunds`)) : Promise.resolve(null),
  ]);
  const refunded = BigInt(order.amount_refunded);
  const remaining = BigInt(order.amount) - refunded;
  const authorized = card?.status === "authorized";

  const { status, label } = orderStatus(order);
  const name = order.merchant_reference || `Order ${shortId(order.id)}`;

  return (
    <div className="grid grid-cols-[minmax(0,1fr)] gap-6 lg:grid-cols-[minmax(0,1fr)_22rem]">
      {inTab(order, "waiting") && <KeepFresh />}
      <div className="min-w-0 space-y-6">
        <Card>
          <CardHeader>
            <CardTitle className="space-y-2">
              <h1 className="text-muted-foreground text-sm font-normal break-words">{name}</h1>
              <p className="tabular flex flex-wrap items-center gap-3 text-3xl font-semibold">
                {restMoney(order.amount, order.currency)} <StatusBadge status={status} label={label} />
              </p>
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
            {order.status === "created" && !authorized && (
              <div className="space-y-2">
                <p className="text-sm font-medium">Send the buyer this link to pay</p>
                <CheckoutLink orderId={order.id} />
              </div>
            )}
            {authorized && order.intent === "authorize" && (
              <div className="space-y-2">
                <p className="text-sm font-medium">The buyer&apos;s bank said yes. Take the money when you are ready, or release the card to cancel.</p>
                <Can permission="payments.manage">
                  <OrderActions orderId={order.id} canCapture canVoid />
                </Can>
              </div>
            )}
            <dl className="grid gap-x-6 gap-y-3 text-sm sm:grid-cols-2">
              <Field label="Created">
                <Time at={order.created} />
              </Field>
              {order.payment_link && (
                <Field label="Bought from">
                  <Link href={`/dashboard/links/${order.payment_link}`} className="underline underline-offset-4">
                    {order.merchant_reference || "Payment link"}
                  </Link>
                </Field>
              )}
              {order.invoice && (
                <Field label="Paid towards">
                  <Link href={`/dashboard/invoices/${order.invoice}`} className="underline underline-offset-4">
                    {order.merchant_reference || "Invoice"}
                  </Link>
                </Field>
              )}
              <Field label="You take the money">{order.intent === "authorize" ? "Later, when you say so" : "As soon as they pay"}</Field>
              <Field label="Paid with">{order.payment ? (card ? "Card" : "jwallet balance") : card ? "Card, not gone through yet" : "Not paid yet"}</Field>
              {order.discount && (
                <Field label="Code used">
                  {order.discount.code} took {restMoney(order.discount.amount, order.currency)} off
                </Field>
              )}
              {order.reward && (
                <Field label="Reward used">
                  {restMoney(order.reward, order.currency)} was on you, {restMoney(Number(order.amount) - order.reward, order.currency)} was paid
                </Field>
              )}
              {card && (
                <Field label="Card">
                  <StatusBadge status={card.status} label={cardStatus(card.status)} />
                </Field>
              )}
              {card?.failure_message && <Field label="Why the card was refused">{card.failure_message}</Field>}
            </dl>
          </CardContent>
        </Card>

        <Sold order={order} />

        {refunds && refunds.data.length > 0 && (
          <Card>
            <CardHeader>
              <CardTitle>
                <h2>Refunds</h2>
              </CardTitle>
              <CardDescription>
                {restMoney(refunded.toString(), order.currency)} went back to the buyer. {restMoney(remaining.toString(), order.currency)} is left.
              </CardDescription>
            </CardHeader>
            <CardContent>
              <ul className="divide-y text-sm">
                {refunds.data.map((refund) => (
                  <li key={refund.id} className="flex items-center justify-between gap-4 py-3">
                    <span className="min-w-0 break-words">
                      {refund.failure_reason ? statusLabel(refund.failure_reason) : refund.reason ? refundReason(refund.reason) : "No reason given"}
                    </span>
                    <span className="flex shrink-0 items-center gap-3">
                      <StatusBadge status={refund.status} label={refund.status === "succeeded" ? "Refunded" : refund.status === "pending" ? "On its way" : undefined} />
                      <span className="tabular font-medium">{restMoney(refund.amount, refund.currency)}</span>
                    </span>
                  </li>
                ))}
              </ul>
            </CardContent>
          </Card>
        )}
      </div>

      <Card className="h-fit">
        <CardHeader>
          <CardTitle>
            <h2>For your records</h2>
          </CardTitle>
          <CardDescription>Quote these if you ask us about this order.</CardDescription>
        </CardHeader>
        <CardContent>
          <dl className="grid gap-3 text-sm">
            <Field label="Order number" mono>
              {order.id}
            </Field>
            {order.payment && (
              <Field label="Payment number" mono>
                {order.payment}
              </Field>
            )}
            {card?.payment_intent && (
              <Field label="Card payment number" mono>
                {card.payment_intent}
              </Field>
            )}
          </dl>
          {order.payment && (
            <div className="mt-6 space-y-3">
              <CheckSale orderId={order.id} />
              <p className="text-muted-foreground text-xs text-pretty">See for yourself that this sale is written down and was never changed.</p>
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}

// Left out for an order that is one amount without tax: the page already says it.
function Sold({ order }: { order: Order }) {
  if (!order.lines?.length) return null;
  const money = (minor: number) => restMoney(minor, order.currency);
  return (
    <Card>
      <CardHeader>
        <CardTitle>
          <h2>What was sold</h2>
        </CardTitle>
      </CardHeader>
      <CardContent className="space-y-4 text-sm">
        <ul className="divide-y">
          {order.lines.map((line, i) => (
            <li key={i} className="flex justify-between gap-4 py-3">
              <span className="min-w-0 break-words">
                {line.quantity > 1 && `${line.quantity} × `}
                {line.kind === "amount" ? line.name || "One amount" : line.kind === "tip" ? "Tip" : line.name}
                {line.detail && <span className="text-muted-foreground block">{line.detail}</span>}
              </span>
              <span className="tabular font-medium">{money(line.amount)}</span>
            </li>
          ))}
        </ul>
        {order.taxes && order.taxes.length > 0 && (
          <dl className="text-muted-foreground space-y-1 border-t pt-4">
            {order.taxes.map((tax) => (
              <div key={`${tax.name} ${tax.percent_ppm}`} className="flex justify-between gap-4">
                <dt>
                  Includes {tax.name} {percent(tax.percent_ppm)}
                </dt>
                <dd className="tabular">{money(tax.amount)}</dd>
              </div>
            ))}
          </dl>
        )}
      </CardContent>
    </Card>
  );
}

function Field({ label, mono, children }: { label: string; mono?: boolean; children: React.ReactNode }) {
  return (
    <div className="min-w-0 space-y-1">
      <dt className="text-muted-foreground text-xs">{label}</dt>
      <dd className={mono ? "font-mono text-xs break-all" : undefined}>{children}</dd>
    </div>
  );
}
