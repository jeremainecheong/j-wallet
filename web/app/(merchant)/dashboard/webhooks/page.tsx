import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { Deliveries } from "@/components/merchant/Deliveries";
import { WithMerchant } from "@/components/merchant/guard";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { DisableWebhookButton, NewWebhookDialog, TestEventDialog } from "@/components/merchant/webhooks";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { eventChoices } from "@/lib/docs/spec";
import { merchantApi, type List, type WebhookDelivery, type WebhookEndpoint } from "@/lib/merchant/api";

export const metadata: Metadata = { title: "Webhooks" };

export default function WebhooksPage() {
  return (
    <>
      <PageHeader
        title="Webhooks"
        description="jwallet tells your server about orders, payments and refunds as they happen, and keeps trying until it answers."
        actions={
          <Can permission="developers.manage">
            <NewWebhookDialog events={eventChoices} />
          </Can>
        }
      />
      <Soon fallback={<Skeleton className="h-72 rounded-xl" />}>
        <WithMerchant>{() => Endpoints()}</WithMerchant>
      </Soon>
    </>
  );
}

const SHOWN = 5;

async function Endpoints() {
  const { data: endpoints } = await merchantApi<List<WebhookEndpoint>>("/v1/webhook_endpoints");
  if (endpoints.length === 0) {
    return (
      <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="key" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[0.95]">No endpoints yet</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Add one to receive events. The{" "}
          <Link href="/docs/webhooks" className="text-foreground font-medium underline underline-offset-4">
            webhook guide
          </Link>{" "}
          shows how to handle them.
        </p>
      </div>
    );
  }
  const deliveries = await Promise.all(
    endpoints.map((e) => merchantApi<List<WebhookDelivery>>(`/v1/webhook_endpoints/${encodeURIComponent(e.id)}/deliveries?limit=${SHOWN}`)),
  );
  // The ones in use first.
  const cards = endpoints
    .map((endpoint, i) => ({ endpoint, latest: deliveries[i] }))
    .sort((a, b) => Number(b.endpoint.status === "enabled") - Number(a.endpoint.status === "enabled"));
  return (
    <div className="space-y-12">
      {deliveries.some((page) => page.data.some((delivery) => delivery.status === "pending" && delivery.attempts === 0)) && <KeepFresh />}
      {cards.map(({ endpoint, latest }) => (
        <Card key={endpoint.id}>
          <CardHeader>
            <CardTitle className="flex flex-wrap items-center gap-2 font-mono text-sm break-all">
              <h2>{endpoint.url}</h2> <StatusBadge status={endpoint.status} />
            </CardTitle>
            <CardDescription className="flex flex-wrap gap-1 pt-1">
              {endpoint.enabled_events.map((event) => (
                <Badge key={event} variant="outline" className={event === "*" ? undefined : "font-mono"}>
                  {event === "*" ? "Every event" : event}
                </Badge>
              ))}
            </CardDescription>
            {endpoint.status === "enabled" && (
              <Can permission="developers.manage">
                <div className="flex flex-wrap gap-2 pt-2">
                  <TestEventDialog endpointId={endpoint.id} url={endpoint.url} events={eventChoices} />
                  <DisableWebhookButton endpointId={endpoint.id} />
                </div>
              </Can>
            )}
          </CardHeader>
          {latest.data.length === 0 ? (
            <CardContent className="text-muted-foreground">
              Nothing sent yet. {endpoint.status === "enabled" && "Send a test to see your server answer."}
            </CardContent>
          ) : (
            <div>
              <Deliveries deliveries={latest.data} />
              <div className="mt-3 -ml-3">
                <Button asChild variant="ghost" size="sm">
                  <Link href={`/dashboard/webhooks/${endpoint.id}`}>
                    Everything sent here <ArrowRight />
                  </Link>
                </Button>
              </div>
            </div>
          )}
        </Card>
      ))}
    </div>
  );
}
