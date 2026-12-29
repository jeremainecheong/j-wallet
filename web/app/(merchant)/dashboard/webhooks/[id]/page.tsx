import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { AlertCircle, ArrowRight, ChevronLeft } from "@/components/icons";
import { Deliveries } from "@/components/merchant/Deliveries";
import { WithMerchant } from "@/components/merchant/guard";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { DisableWebhookButton, ResendFailedButton, TestEventDialog } from "@/components/merchant/webhooks";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { eventChoices } from "@/lib/docs/spec";
import { MerchantApiError, merchantApi, type List, type WebhookDelivery, type WebhookEndpoint } from "@/lib/merchant/api";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Webhook deliveries" };

type Props = { params: Promise<{ id: string }>; searchParams: Promise<{ status?: string; after?: string }> };

export default function EndpointPage(props: Props) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/webhooks">
          <ChevronLeft /> Webhooks
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
        <WithMerchant>{() => Endpoint(props)}</WithMerchant>
      </Suspense>
    </>
  );
}

const FILTERS = [
  { status: "", label: "All" },
  { status: "failed", label: "Not received" },
  { status: "pending", label: "Trying" },
  { status: "succeeded", label: "Received" },
];

async function Endpoint({ params, searchParams }: Props) {
  const { id } = await params;
  const { status: asked = "", after = "" } = await searchParams;
  const status = FILTERS.some((filter) => filter.status === asked) ? asked : "";
  const path = `/v1/webhook_endpoints/${encodeURIComponent(id)}`;
  const query = new URLSearchParams({ limit: "25", ...(status ? { status } : {}), ...(after ? { starting_after: after } : {}) });
  let endpoint: WebhookEndpoint;
  let page: List<WebhookDelivery>;
  let failed: List<WebhookDelivery>;
  try {
    [endpoint, page, failed] = await Promise.all([
      merchantApi<WebhookEndpoint>(path),
      merchantApi<List<WebhookDelivery>>(`${path}/deliveries?${query}`),
      merchantApi<List<WebhookDelivery>>(`${path}/deliveries?status=failed&limit=10`),
    ]);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>
            <h1>Endpoint not found</h1>
          </CardTitle>
          <CardDescription>It may belong to another business.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const here = (changes: Record<string, string>) => {
    const next = new URLSearchParams(Object.entries(changes).filter(([, value]) => value));
    return `/dashboard/webhooks/${endpoint.id}${next.size ? `?${next}` : ""}`;
  };
  const enabled = endpoint.status === "enabled";
  // Tests are not worth sending again.
  const lost = failed.data.some((delivery) => !delivery.test_event);
  return (
    <>
      {page.data.some((delivery) => delivery.status === "pending" && delivery.attempts === 0) && <KeepFresh />}
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0 space-y-2">
          <h1 className="font-mono text-lg font-medium break-all">{endpoint.url}</h1>
          <StatusBadge status={endpoint.status} />
        </div>
        {enabled && (
          <Can permission="developers.manage">
            <div className="flex flex-wrap gap-2">
              <TestEventDialog endpointId={endpoint.id} url={endpoint.url} events={eventChoices} />
              <DisableWebhookButton endpointId={endpoint.id} />
            </div>
          </Can>
        )}
      </div>
      {lost && enabled && (
        <Alert role="status">
          <AlertCircle />
          <AlertTitle>Some events never arrived</AlertTitle>
          <AlertDescription className="gap-3">
            We tried each one 20 times over about three days. Once your server is working, send them again.
            <Can permission="developers.manage">
              <ResendFailedButton endpointId={endpoint.id} />
            </Can>
          </AlertDescription>
        </Alert>
      )}
      <nav aria-label="Filter deliveries" className="flex flex-wrap gap-1">
        {FILTERS.map((filter) => (
          <Link
            key={filter.status}
            href={here({ status: filter.status })}
            aria-current={filter.status === status ? "page" : undefined}
            className={cn(
              "focus-visible:ring-ring/50 rounded-full px-3.5 py-2 text-sm font-medium outline-none focus-visible:ring-[3px]",
              filter.status === status ? "bg-primary text-primary-foreground" : "text-muted-foreground hover:bg-accent hover:text-foreground",
            )}
          >
            {filter.label}
          </Link>
        ))}
      </nav>
      <Card className="overflow-hidden py-0">
        {page.data.length === 0 ? (
          <CardContent className="text-muted-foreground py-14 text-center text-sm">
            {status || after ? "Nothing here." : "Nothing sent yet."}
          </CardContent>
        ) : (
          <Deliveries deliveries={page.data} />
        )}
      </Card>
      {(after || page.has_more) && (
        <div className="flex justify-between gap-2">
          {after ? (
            <Button asChild variant="outline" size="sm">
              <Link href={here({ status })}>Newest</Link>
            </Button>
          ) : (
            <span />
          )}
          {page.has_more && (
            <Button asChild variant="outline" size="sm">
              <Link href={here({ status, after: page.data.at(-1)!.event })}>
                Older <ArrowRight />
              </Link>
            </Button>
          )}
        </div>
      )}
    </>
  );
}
