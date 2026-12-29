import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Browser, ChevronLeft } from "@/components/icons";
import { EditLinkDialog, SwitchLinkButton } from "@/components/links/forms";
import { ShareLink } from "@/components/links/ShareLink";
import { WithMerchant } from "@/components/merchant/guard";
import { OrderList } from "@/components/merchant/OrderList";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type List, type Order, type PaymentLink } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { LINK_STATE_LABEL, linkState, priceText, publicUrl, salesText } from "@/lib/merchant/paymentLinks";
import { siteOrigin } from "@/lib/origin";

export const metadata: Metadata = { title: "Payment link" };

type Params = Promise<{ id: string }>;

export default function PaymentLinkPage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/links">
          <ChevronLeft /> Payment links
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-[36rem] rounded-[2rem]" />}>
        <WithMerchant>{() => LinkDetail({ params })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function LinkDetail({ params }: { params: Params }) {
  const id = encodeURIComponent((await params).id);
  let link: PaymentLink;
  let orders: List<Order>;
  try {
    [link, orders] = await Promise.all([
      merchantApi<PaymentLink>(`/v1/payment_links/${id}`),
      merchantApi<List<Order>>(`/v1/orders?limit=100&payment_link=${id}`),
    ]);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>Payment link not found</CardTitle>
          <CardDescription>It may belong to another business.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const origin = await siteOrigin();
  const state = linkState(link);
  const now = Math.floor(new Date().getTime() / 1000);
  return (
    <>
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0 space-y-2">
          <h1 className="font-display text-3xl leading-[1.1] break-words md:text-[2.25rem]">{link.title}</h1>
          <p className="text-muted-foreground flex flex-wrap items-center gap-x-3 gap-y-1 text-[0.95rem]">
            <span className="text-foreground font-medium">{priceText(link)}</span>
            <StatusBadge status={state} label={LINK_STATE_LABEL[state]} />
          </p>
          {link.description && <p className="text-muted-foreground max-w-2xl text-[0.95rem] text-pretty">{link.description}</p>}
        </div>
        <Can permission="payments.manage">
          <div className="flex items-center gap-2">
            <EditLinkDialog link={link} />
            <SwitchLinkButton link={link} />
          </div>
        </Can>
      </div>
      <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_21rem]">
        <div className="min-w-0 space-y-6 max-lg:order-2">
          <section aria-label="Collected" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
            <h2 className="text-vault-muted text-sm">Collected</h2>
            <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]">
              {restMoney(link.amount_collected, link.currency)}
            </p>
            <p className="text-vault-muted mt-3 text-sm">{salesText(link.sales)}, before fees and refunds.</p>
            {link.quantity !== null && link.remaining !== null && <Stock quantity={link.quantity} remaining={link.remaining} />}
          </section>
          {orders.data.length > 0 ? (
            <OrderList orders={orders.data} more={orders.has_more} now={now} initialSearch="" />
          ) : (
            <div className="surface px-6 py-12 text-center">
              <p className="font-medium">Nobody has bought this yet</p>
              <p className="text-muted-foreground mt-1 text-sm">Each sale shows up here the moment it is paid.</p>
            </div>
          )}
        </div>
        <section aria-label="Share" className="surface space-y-2 p-6">
          <ShareLink url={publicUrl(link, origin)} title={link.title} />
          {state !== "off" && (
            <Button asChild variant="outline" className="w-full">
              <Link href={`/dashboard/website?link=${link.id}`}>
                <Browser /> Add to your website
              </Link>
            </Button>
          )}
        </section>
      </div>
    </>
  );
}

function Stock({ quantity, remaining }: { quantity: number; remaining: number }) {
  const gone = quantity - remaining;
  return (
    <div className="mt-6 text-sm">
      <div className="h-1.5 rounded-full bg-white/12" aria-hidden>
        <div className="bg-gold h-full rounded-full" style={{ width: `${(gone / quantity) * 100}%` }} />
      </div>
      <p className="mt-2 flex justify-between gap-4">
        <span>
          {gone} of {quantity} gone
        </span>
        <span className="text-vault-muted">{remaining === 0 ? "None left" : `${remaining} left`}</span>
      </p>
    </div>
  );
}
