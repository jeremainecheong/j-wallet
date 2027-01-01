import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { CheckSale } from "@/components/books/CheckSale";
import { CheckoutLink, OrderActions, RefundDialog } from "@/components/merchant/forms";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { WithMerchant } from "@/components/merchant/guard";
import { Headline, Tally } from "@/components/merchant/Stage";
import { Time } from "@/components/Time";
import { Can } from "@/components/team/Can";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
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
      <Suspense fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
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
    <>
      {inTab(order, "waiting") && <KeepFresh />}
      <Tally aria-label="Order">
        <Headline
          as="h1"
          label={<span className="break-words">{name}</span>}
          value={restMoney(order.amount, order.currency)}
          note={
            <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
              <StatusBadge status={status} label={label} />
              <Time at={order.created} />
            </span>
          }
        />
        <div className="min-w-0 md:justify-self-end">
          {order.status === "created" && !authorized && (
            <div className="space-y-2">
              <p className="font-medium">Send the buyer this link to pay</p>
              <CheckoutLink orderId={order.id} />
            </div>
          )}
          {authorized && order.intent === "authorize" && (
            <div className="max-w-sm space-y-3">
              <p className="text-pretty">The buyer&apos;s bank said yes. Take the money when you are ready, or release the card to cancel.</p>
              <Can permission="payments.manage">
                <OrderActions orderId={order.id} canCapture canVoid />
              </Can>
            </div>
          )}
          {order.status === "completed" && remaining > BigInt(0) && (
            <Can permission="payments.manage">
              <RefundDialog orderId={order.id} currency={order.currency} remaining={restMoney(remaining.toString(), order.currency)} />
            </Can>
          )}
        </div>
      </Tally>
      <div className="grid grid-cols-[minmax(0,1fr)] gap-x-14 gap-y-10 xl:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="min-w-0 space-y-10">
          <Sold order={order} />
          {refunds && refunds.data.length > 0 && (
            <section aria-labelledby="refunds">
              <h2 id="refunds" className="font-display text-2xl">
                Refunds
              </h2>
              <p className="text-muted-foreground mt-1">
                {restMoney(refunded.toString(), order.currency)} went back to the buyer. {restMoney(remaining.toString(), order.currency)} is left.
              </p>
              <ul className="mt-4 divide-y border-y">
                {refunds.data.map((refund) => (
                  <li key={refund.id} className="flex items-center justify-between gap-4 py-4">
                    <span className="min-w-0 break-words">
                      {refund.failure_reason ? statusLabel(refund.failure_reason) : refund.reason ? refundReason(refund.reason) : "No reason given"}
                    </span>
                    <span className="flex shrink-0 items-center gap-3">
                      <StatusBadge status={refund.status} label={refund.status === "succeeded" ? "Refunded" : refund.status === "pending" ? "On its way" : undefined} />
                      <span className="tabular font-semibold">{restMoney(refund.amount, refund.currency)}</span>
                    </span>
                  </li>
                ))}
              </ul>
            </section>
          )}
          <section aria-labelledby="how">
            <h2 id="how" className="font-display mb-4 text-2xl">
              How it was paid
            </h2>
            <dl className="grid gap-x-10 border-t sm:grid-cols-2">
              <Field label="Paid with">{order.payment ? (card ? "Card" : "jwallet balance") : card ? "Card, not gone through yet" : "Not paid yet"}</Field>
              <Field label="You take the money">{order.intent === "authorize" ? "Later, when you say so" : "As soon as they pay"}</Field>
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
          </section>
        </div>

        <section aria-labelledby="records" className="h-fit">
          <h2 id="records" className="text-[1.15rem] font-semibold tracking-tight">
            For your records
          </h2>
          <p className="text-muted-foreground mt-1 text-sm">Quote these if you ask us about this order.</p>
          <dl className="mt-4 border-t">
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
              <p className="text-muted-foreground text-sm text-pretty">See for yourself that this sale is written down and was never changed.</p>
            </div>
          )}
        </section>
      </div>
    </>
  );
}

// Left out for an order that is one amount without tax: the page already says it.
function Sold({ order }: { order: Order }) {
  if (!order.lines?.length) return null;
  const money = (minor: number) => restMoney(minor, order.currency);
  return (
    <section aria-labelledby="sold">
      <h2 id="sold" className="font-display mb-4 text-2xl">
        What was sold
      </h2>
      <ul className="divide-y border-y">
        {order.lines.map((line, i) => (
          <li key={i} className="flex justify-between gap-4 py-4">
            <span className="min-w-0 break-words">
              {line.quantity > 1 && `${line.quantity} × `}
              {line.kind === "amount" ? line.name || "One amount" : line.kind === "tip" ? "Tip" : line.name}
              {line.detail && <span className="text-muted-foreground block text-sm">{line.detail}</span>}
            </span>
            <span className="tabular font-semibold">{money(line.amount)}</span>
          </li>
        ))}
      </ul>
      {order.taxes && order.taxes.length > 0 && (
        <dl className="text-muted-foreground mt-4 space-y-1 text-sm">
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
    </section>
  );
}

function Field({ label, mono, children }: { label: string; mono?: boolean; children: React.ReactNode }) {
  return (
    <div className="min-w-0 border-b py-4">
      <dt className="text-muted-foreground text-sm">{label}</dt>
      <dd className={mono ? "mt-1 font-mono text-xs break-all" : "mt-0.5 font-medium"}>{children}</dd>
    </div>
  );
}
