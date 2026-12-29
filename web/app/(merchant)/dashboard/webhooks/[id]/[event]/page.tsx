import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Code } from "@/components/docs/Code";
import { ChevronLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { ResendButton } from "@/components/merchant/webhooks";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type WebhookAttempt, type WebhookDeliveryDetail } from "@/lib/merchant/api";
import { deliveryProblem, deliveryStatus } from "@/lib/merchant/words";

export const metadata: Metadata = { title: "Webhook delivery" };

type Params = Promise<{ id: string; event: string }>;

export default function DeliveryPage({ params }: { params: Params }) {
  return (
    <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
      <WithMerchant>{() => Delivery({ params })}</WithMerchant>
    </Suspense>
  );
}

async function Delivery({ params }: { params: Params }) {
  const { id, event } = await params;
  const back = (
    <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
      <Link href={`/dashboard/webhooks/${encodeURIComponent(id)}`}>
        <ChevronLeft /> Everything sent here
      </Link>
    </Button>
  );
  let delivery: WebhookDeliveryDetail;
  try {
    delivery = await merchantApi<WebhookDeliveryDetail>(`/v1/webhook_endpoints/${encodeURIComponent(id)}/deliveries/${encodeURIComponent(event)}`);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <>
        {back}
        <Card>
          <CardHeader>
            <CardTitle>
              <h1>Delivery not found</h1>
            </CardTitle>
            <CardDescription>This event was not sent to this address.</CardDescription>
          </CardHeader>
        </Card>
      </>
    );
  }
  const problem = delivery.status === "succeeded" ? null : deliveryProblem(delivery.last_response_status, delivery.last_error);
  return (
    <>
      {back}
      {delivery.status === "pending" && <KeepFresh />}
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0 space-y-2">
          <h1 className="font-mono text-xl font-medium break-all">{delivery.event_type}</h1>
          <p className="flex flex-wrap items-center gap-2">
            <StatusBadge status={delivery.status} label={deliveryStatus(delivery.status)} />
            {delivery.test_event && <Badge variant="outline">Test</Badge>}
            {delivery.status === "pending" && delivery.attempts > 0 && delivery.next_attempt && (
              <span className="text-muted-foreground text-sm">
                Next try <Time at={delivery.next_attempt} />
              </span>
            )}
          </p>
          {problem && <p className="text-muted-foreground max-w-prose text-sm text-pretty">{problem}</p>}
        </div>
        <Can permission="developers.manage">
          <ResendButton endpointId={delivery.webhook_endpoint} eventId={delivery.event} label="Send again" />
        </Can>
      </div>
      <div className="grid items-start gap-6 lg:grid-cols-2">
        <Card>
          <CardHeader>
            <CardTitle>
              <h2>What your server answered</h2>
            </CardTitle>
          </CardHeader>
          <CardContent>
            {delivery.attempt_log.length === 0 ? (
              <p className="text-muted-foreground text-sm">Not sent yet.</p>
            ) : (
              <ol className="divide-y">
                {delivery.attempt_log.map((attempt) => (
                  <Attempt key={attempt.number} attempt={attempt} />
                ))}
              </ol>
            )}
          </CardContent>
        </Card>
        <div className="min-w-0 space-y-3">
          <Code title="What we sent" language="json">
            {JSON.stringify(JSON.parse(delivery.body), null, 2)}
          </Code>
          <p className="text-muted-foreground px-1 text-xs">
            Laid out here for reading. The signature covers the text as it was sent, on one line. Event id{" "}
            <span className="font-mono break-all">{delivery.event}</span>
          </p>
        </div>
      </div>
    </>
  );
}

function Attempt({ attempt }: { attempt: WebhookAttempt }) {
  const answer = attempt.response_body || attempt.error;
  return (
    <li className="space-y-2 py-4 first:pt-0 last:pb-0">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <p className="font-medium">
          {attempt.response_status ? `Answered ${attempt.response_status}` : "No answer"}
          <span className="text-muted-foreground ml-2 text-sm font-normal">
            {attempt.duration_ms.toLocaleString("en-US")} ms{attempt.trigger === "resend" && ", sent again by hand"}
          </span>
        </p>
        <p className="text-muted-foreground text-xs">
          <Time at={attempt.started} />
        </p>
      </div>
      {answer && (
        <pre tabIndex={0} className="bg-muted focus-visible:ring-ring/50 max-h-40 overflow-auto rounded-xl p-3 text-xs whitespace-pre-wrap outline-none focus-visible:ring-[3px] [overflow-wrap:anywhere]">
          {answer}
        </pre>
      )}
    </li>
  );
}
