import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { StatusBadge } from "@/components/StatusBadge";
import { HandOver, SubscriberActions } from "@/components/subscriptions/forms";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type List } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { dayStyle, nextStep, refusedText, stillLeft, subscriberMark, termsText, who, whyLeft, type PassUse, type Subscriber, type SubscriberPayment } from "@/lib/merchant/subscriptions";

export const metadata: Metadata = { title: "Member" };

type Params = Promise<{ id: string }>;

export default function SubscriberPage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/subscriptions">
          <ChevronLeft /> Subscriptions
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-[30rem] rounded-[2rem]" />}>
        <WithMerchant>{() => SubscriberDetail({ params })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function SubscriberDetail({ params }: { params: Params }) {
  const id = encodeURIComponent((await params).id);
  let sub: Subscriber;
  let payments: List<SubscriberPayment>;
  let uses: List<PassUse>;
  try {
    [sub, payments, uses] = await Promise.all([
      merchantApi<Subscriber>(`/v1/subscriptions/${id}`),
      merchantApi<List<SubscriberPayment>>(`/v1/subscriptions/${id}/payments`),
      merchantApi<List<PassUse>>(`/v1/subscriptions/${id}/uses`),
    ]);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>Member not found</CardTitle>
          <CardDescription>They may belong to another business.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const { status, label } = subscriberMark(sub);
  const next = nextStep(sub);
  return (
    <>
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0 space-y-2">
          <h1 className="font-display text-3xl leading-[1.1] break-all md:text-[2.25rem]">{who(sub)}</h1>
          <p className="text-muted-foreground flex flex-wrap items-center gap-x-3 gap-y-1 text-[0.95rem]">
            <Link href={`/dashboard/subscriptions/plans/${sub.plan}`} className="text-foreground font-medium underline-offset-4 hover:underline">
              {sub.plan_name}
            </Link>
            <span>{termsText(sub)}</span>
            <StatusBadge status={status} label={label} />
          </p>
        </div>
        <Can permission="payments.manage">
          <div className="flex flex-wrap items-center gap-2">
            <HandOver subscriber={sub} />
            <SubscriberActions subscriber={sub} />
          </div>
        </Can>
      </div>
      <dl className="surface rise-in grid sm:grid-cols-3 sm:divide-x max-sm:divide-y">
        <Fact label={next.label}>{next.at ? <Time at={next.at} day={dayStyle(sub)} /> : "No date yet"}</Fact>
        <Fact label="Pays with">{sub.pay_with === "card" ? "A card" : "Their balance"}</Fact>
        <Fact label="Joined">
          <Time at={sub.created} day />
        </Fact>
      </dl>
      {sub.status === "past_due" && (
        <p className="text-muted-foreground text-pretty">
          {refusedText(sub.failure_code)}. {sub.next_try_at ? "We told them and will try again by ourselves." : "Trying again would not help, so we asked them to choose another way to pay."}
        </p>
      )}
      {sub.status === "canceled" && <p className="text-muted-foreground">{whyLeft(sub)}</p>}
      {sub.includes && <Used sub={sub} uses={uses.data} />}
      <section aria-label="Payments" className="space-y-3">
        <h2 className="font-display text-xl">Payments</h2>
        {payments.data.length === 0 ? (
          <div className="surface text-muted-foreground px-6 py-10 text-center text-sm">None yet. The first one follows the free days.</div>
        ) : (
          <ul className="surface divide-y overflow-hidden">
            {payments.data.map((payment) => (
              <li key={payment.id} className="hover:bg-muted/40 relative flex items-center justify-between gap-4 px-5 py-3.5 md:px-6">
                <div className="min-w-0 text-sm">
                  <Link
                    href={`/dashboard/orders/${payment.order}`}
                    className="focus-visible:after:ring-ring/60 font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
                  >
                    <Time at={payment.period_start} day={dayStyle(sub)} /> to <Time at={payment.period_end} day={dayStyle(sub)} />
                  </Link>
                  <span className="text-muted-foreground block">
                    {payment.status === "paid" ? "Paid" : payment.status === "failed" ? "Never paid" : "Not paid yet"}
                    {payment.tries > 1 && `, ${payment.tries} tries`}
                    {payment.plan_name && payment.plan_name !== sub.plan_name && `, ${payment.plan_name}`}
                    {payment.credit > 0 && `, after ${restMoney(payment.credit, payment.currency)} off for switching`}
                  </span>
                </div>
                <span className={payment.status === "paid" ? "tabular font-semibold" : "tabular text-muted-foreground"}>{restMoney(payment.amount, payment.currency)}</span>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}

function Used({ sub, uses }: { sub: Subscriber; uses: PassUse[] }) {
  const running = sub.status === "active" || sub.status === "trialing";
  return (
    <section aria-label="Used" className="space-y-3">
      <div>
        <h2 className="font-display text-xl">Used at the counter</h2>
        {running && <p className="text-muted-foreground mt-0.5 text-sm">{stillLeft(sub)}.</p>}
      </div>
      {uses.length === 0 ? (
        <div className="surface text-muted-foreground px-6 py-10 text-center text-sm">Nothing yet.</div>
      ) : (
        <ul className="surface divide-y overflow-hidden" data-testid="member-uses">
          {uses.slice(0, 10).map((use) => (
            <li key={use.id} className="flex items-center justify-between gap-4 px-5 py-3 text-sm md:px-6">
              <span className={use.undone_at ? "text-muted-foreground" : "font-medium"}>
                <Time at={use.used_at} />
              </span>
              <span className="text-muted-foreground">
                {use.undone_at ? "Given back" : use.used_by === "shop" ? "Handed over by you" : <span className="tabular">{use.number}</span>}
              </span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Fact({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="px-6 py-4">
      <dt className="text-muted-foreground text-sm">{label}</dt>
      <dd className="mt-0.5 font-semibold">{children}</dd>
    </div>
  );
}
