import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Browser, ChevronLeft } from "@/components/icons";
import { EditLinkDialog, SwitchLinkButton } from "@/components/links/forms";
import { ShareLink } from "@/components/links/ShareLink";
import { WithMerchant } from "@/components/merchant/guard";
import { Headline, Tally } from "@/components/merchant/Stage";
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
      <Suspense fallback={<Skeleton className="h-[36rem] rounded-[1.75rem]" />}>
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
          <h1 className="font-display text-3xl leading-[0.98] break-words md:text-[2.25rem]">{link.title}</h1>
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
      <div className="grid items-start gap-x-14 gap-y-8 xl:grid-cols-[minmax(0,1fr)_21rem]">
        <div className="min-w-0 space-y-10 max-xl:order-2">
          <Tally aria-label="Collected">
            <Headline label="Collected" value={restMoney(link.amount_collected, link.currency)} note={`${salesText(link.sales)}, before fees and refunds.`} />
            {link.quantity !== null && link.remaining !== null && <Stock quantity={link.quantity} remaining={link.remaining} />}
          </Tally>
          {orders.data.length > 0 ? (
            <OrderList orders={orders.data} more={orders.has_more} now={now} initialSearch="" />
          ) : (
            <div className="flex flex-col items-center py-10 text-center">
              <ArtIcon name="receipt" className="mb-5 size-32" />
              <p className="font-display text-2xl">Nobody has bought this yet</p>
              <p className="text-muted-foreground mt-2">Each sale shows up here the moment it is paid.</p>
            </div>
          )}
        </div>
        <section aria-label="Share" className="bg-accent space-y-2 rounded-[1.75rem] p-6">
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
    <div>
      <p className="flex justify-between gap-4">
        <span className="font-semibold">
          {gone} of {quantity} gone
        </span>
        <span className="text-muted-foreground">{remaining === 0 ? "None left" : `${remaining} left`}</span>
      </p>
      <div className="bg-foreground/10 mt-3 h-1.5 overflow-hidden rounded-full" aria-hidden>
        <div className="bg-primary bar-grow h-full rounded-full" style={{ width: `${(gone / quantity) * 100}%` }} />
      </div>
    </div>
  );
}
