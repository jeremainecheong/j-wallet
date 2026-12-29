import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DisableWebhookButton, NewWebhookDialog, ResendButton } from "@/components/merchant/forms";
import { Time } from "@/components/Time";
import { WithMerchant } from "@/components/merchant/guard";
import { Can } from "@/components/team/Can";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { merchantApi, type List, type WebhookDelivery, type WebhookEndpoint } from "@/lib/merchant/api";

export const metadata: Metadata = { title: "Webhooks" };

export default function WebhooksPage() {
  return (
    <>
      <PageHeader
        title="Webhooks"
        description="jwallet tells your server about orders, payments and refunds as they happen. Deliveries are signed and retried."
        actions={
          <Can permission="developers.manage">
            <NewWebhookDialog />
          </Can>
        }
      />
      <Suspense fallback={<Skeleton className="h-72 rounded-xl" />}>
        <WithMerchant>{() => Endpoints()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Endpoints() {
  const { data: endpoints } = await merchantApi<List<WebhookEndpoint>>("/v1/webhook_endpoints");
  if (endpoints.length === 0) {
    return (
      <Card>
        <CardContent className="text-muted-foreground py-16 text-center text-sm">
          No endpoints yet. Add one to receive events. The{" "}
          <Link href="/docs/webhooks" className="text-foreground font-medium underline underline-offset-4">
            webhook guide
          </Link>{" "}
          shows how to handle them.
        </CardContent>
      </Card>
    );
  }
  const deliveries = await Promise.all(
    endpoints.map((e) => merchantApi<List<WebhookDelivery>>(`/v1/webhook_endpoints/${encodeURIComponent(e.id)}/deliveries?limit=10`)),
  );
  return (
    <div className="space-y-6">
      {endpoints.map((endpoint, i) => (
        <Card key={endpoint.id} className="pb-0">
          <CardHeader>
            <CardTitle className="flex flex-wrap items-center gap-2 font-mono text-sm break-all">
              <h2>{endpoint.url}</h2> <StatusBadge status={endpoint.status} />
            </CardTitle>
            <CardDescription className="flex flex-wrap gap-1 pt-1">
              {endpoint.enabled_events.map((event) => (
                <Badge key={event} variant="outline" className="font-mono">
                  {event === "*" ? "every event" : event}
                </Badge>
              ))}
            </CardDescription>
            {endpoint.status === "enabled" && (
              <CardAction>
                <Can permission="developers.manage">
                  <DisableWebhookButton endpointId={endpoint.id} />
                </Can>
              </CardAction>
            )}
          </CardHeader>
          {deliveries[i].data.length === 0 ? (
            <CardContent className="text-muted-foreground pb-6 text-sm">No deliveries yet.</CardContent>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead className="pl-6">Event</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead className="hidden md:table-cell">Attempts</TableHead>
                  <TableHead className="hidden md:table-cell">Last response</TableHead>
                  <TableHead className="hidden lg:table-cell">Created</TableHead>
                  <TableHead className="w-12">
                    <span className="sr-only">Send again</span>
                  </TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {deliveries[i].data.map((delivery) => (
                  <TableRow key={delivery.event}>
                    <TableCell className="pl-6 max-md:w-full max-md:max-w-0">
                      <div className="truncate font-mono text-xs">{delivery.event_type}</div>
                      <div className="text-muted-foreground truncate font-mono text-xs">{delivery.event}</div>
                    </TableCell>
                    <TableCell>
                      <StatusBadge status={delivery.status} />
                    </TableCell>
                    <TableCell className="tabular hidden md:table-cell">{delivery.attempts}</TableCell>
                    <TableCell className="text-muted-foreground hidden max-w-56 truncate md:table-cell">
                      {delivery.last_response_status ?? delivery.last_error ?? "—"}
                    </TableCell>
                    <TableCell className="text-muted-foreground hidden lg:table-cell"><Time at={delivery.created} /></TableCell>
                    <TableCell>
                      <Can permission="developers.manage">
                        <ResendButton endpointId={endpoint.id} eventId={delivery.event} />
                      </Can>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          )}
        </Card>
      ))}
    </div>
  );
}
