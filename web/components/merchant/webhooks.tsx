"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import {
  createWebhook,
  deliveryOutcome,
  disableWebhook,
  resendFailedWebhooks,
  resendWebhook,
  sendTestWebhook,
} from "@/app/(merchant)/dashboard/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Check, Loader2, Plus, RotateCcw, Send, X } from "@/components/icons";
import { CopyButton } from "@/components/merchant/forms";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import type { WebhookDelivery, WebhookDeliveryDetail } from "@/lib/merchant/api";
import { deliveryProblem } from "@/lib/merchant/words";
import { useAction } from "@/lib/reach";

export function NewWebhookDialog({ events }: { events: EventChoice[] }) {
  const [state, submit, pending] = useAction(createWebhook);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
  const [every, setEvery] = useState(true);
  const created = dialog.shown?.ok ? dialog.shown.endpoint : null;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button>
          <Plus /> Add endpoint
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        {created ? (
          <div className="grid grid-cols-1 gap-4">
            <DialogHeader>
              <DialogTitle>Endpoint added</DialogTitle>
              <DialogDescription>Copy the signing secret now. It is shown only once.</DialogDescription>
            </DialogHeader>
            <div className="flex items-center gap-2">
              <code className="bg-muted flex-1 truncate rounded-md border px-3 py-2 font-mono text-xs">{created.secret}</code>
              {created.secret && <CopyButton value={created.secret} />}
            </div>
            <DialogFooter>
              <Button onClick={dialog.close}>Done</Button>
            </DialogFooter>
          </div>
        ) : (
          <Form action={action} className="grid gap-4">
            <DialogHeader>
              <DialogTitle>Add a webhook endpoint</DialogTitle>
              <DialogDescription>jwallet tells this address about each event you pick, and tries again if it does not answer.</DialogDescription>
            </DialogHeader>
            <div className="grid gap-2">
              <Label htmlFor="webhook-url">Endpoint URL</Label>
              <Input id="webhook-url" name="url" type="url" placeholder="https://example.com/webhooks" required />
            </div>
            <fieldset className="grid gap-2">
              <legend className="mb-2 text-sm font-medium">Events</legend>
              <label className="flex items-center gap-2 text-sm">
                <input type="checkbox" name="events" value="*" checked={every} onChange={(e) => setEvery(e.target.checked)} className="accent-primary size-4" />
                Every event, new kinds included
              </label>
              <div hidden={every} className="divide-border/60 max-h-52 divide-y overflow-y-auto rounded-xl border">
                {events.map(({ type, description }) => (
                  <label key={type} className="flex gap-2 px-3 py-2.5 text-sm">
                    <input type="checkbox" name="events" value={type} disabled={every} className="accent-primary mt-0.5 size-4 shrink-0" />
                    <span className="min-w-0">
                      <span className="block font-mono text-xs break-all">{type}</span>
                      <span className="text-muted-foreground mt-0.5 block text-xs">{description}</span>
                    </span>
                  </label>
                ))}
              </div>
            </fieldset>
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Add endpoint
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}

export function DisableWebhookButton({ endpointId }: { endpointId: string }) {
  const [state, action, pending] = useAction(disableWebhook);
  return (
    <Form action={action} className="flex items-center gap-2">
      <input type="hidden" name="endpointId" value={endpointId} />
      <Button type="submit" size="sm" variant="outline" disabled={pending}>
        {pending ? <Loader2 className="animate-spin" /> : <X />} Disable
      </Button>
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
    </Form>
  );
}

export function ResendButton({ endpointId, eventId, label }: { endpointId: string; eventId: string; label?: string }) {
  const [state, action, pending] = useToastAction(resendWebhook, "On its way again");
  return (
    <Form action={action} className="inline-flex items-center gap-2">
      <input type="hidden" name="endpointId" value={endpointId} />
      <input type="hidden" name="eventId" value={eventId} />
      <Button type="submit" size="sm" variant={label ? "outline" : "ghost"} disabled={pending} aria-label={label ? undefined : "Send again"}>
        {pending ? <Loader2 className="animate-spin" /> : state?.ok ? <Check /> : <Send />} {label}
      </Button>
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
    </Form>
  );
}

export function ResendFailedButton({ endpointId }: { endpointId: string }) {
  const [state, action, pending] = useToastAction(resendFailedWebhooks, ({ count, more }) =>
    count === 0 ? "Nothing left to send" : `Sending ${count.toLocaleString()} again${more ? ". Press once more for the rest." : ""}`,
  );
  return (
    <Form action={action} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="endpointId" value={endpointId} />
      <Button type="submit" size="sm" disabled={pending}>
        {pending ? <Loader2 className="animate-spin" /> : <RotateCcw />} Send them all again
      </Button>
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
    </Form>
  );
}

export type EventChoice = { type: string; description: string };

// Sends an invented event and waits for what the shop's server says to it.
export function TestEventDialog({ endpointId, url, events }: { endpointId: string; url: string; events: EventChoice[] }) {
  const [state, action, pending] = useAction(sendTestWebhook);
  const dialog = useDialogState(state, pending);
  const [type, setType] = useState("order.completed");
  const sent = dialog.shown?.ok ? dialog.shown.delivery : null;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline">
          <Send /> Send a test
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid grid-cols-1 gap-5">
          <DialogHeader>
            <DialogTitle>Send a test event</DialogTitle>
            <DialogDescription>
              An invented event, signed like a real one. It is marked as a test, and nothing in your shop changes.
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="endpointId" value={endpointId} />
          <input type="hidden" name="eventType" value={type} />
          <p className="bg-muted truncate rounded-xl px-3 py-2 font-mono text-xs" title={url}>
            {url}
          </p>
          <div className="grid gap-2">
            <Label htmlFor={`test-event-${endpointId}`}>Event</Label>
            <Select value={type} onValueChange={setType}>
              <SelectTrigger id={`test-event-${endpointId}`} className="w-full font-mono text-xs">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {events.map((event) => (
                  <SelectItem key={event.type} value={event.type} className="font-mono text-xs">
                    {event.type}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            <p className="text-muted-foreground text-xs">{events.find((event) => event.type === type)?.description}</p>
          </div>
          <FormError state={dialog.shown} />
          {sent && <TestOutcome key={sent.event} delivery={sent} />}
          <DialogFooter>
            {sent && (
              <Button asChild variant="outline">
                <Link href={`/dashboard/webhooks/${endpointId}/${sent.event}`} onClick={dialog.close}>
                  See what was sent
                </Link>
              </Button>
            )}
            <Button type="submit" disabled={pending}>
              {pending ? <Loader2 className="animate-spin" /> : <Send />} {sent ? "Send another" : "Send test event"}
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

const LOOK_EVERY = 600;
// A server gets 20 seconds to answer.
const GIVE_UP_AFTER = 25_000;

function TestOutcome({ delivery }: { delivery: WebhookDelivery }) {
  const [found, setFound] = useState<WebhookDeliveryDetail | "late" | null>(null);
  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const started = Date.now();
    const look = async () => {
      const outcome = await deliveryOutcome(delivery.webhook_endpoint, delivery.event).catch(() => null);
      if (stopped) return;
      if (outcome) setFound(outcome);
      else if (Date.now() - started > GIVE_UP_AFTER) setFound("late");
      else timer = setTimeout(look, LOOK_EVERY);
    };
    timer = setTimeout(look, 250);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [delivery]);

  if (!found) {
    return (
      <p role="status" className="text-muted-foreground flex items-center gap-2 text-sm">
        <Loader2 className="size-4 animate-spin" /> Waiting for your server to answer
      </p>
    );
  }
  if (found === "late") {
    return (
      <p role="status" className="text-muted-foreground text-sm">
        Still on its way. The result will be in the list of deliveries.
      </p>
    );
  }
  const attempt = found.attempt_log[0];
  if (found.status === "succeeded") {
    return (
      <Alert role="status" data-testid="test-outcome">
        <Check />
        <AlertTitle>Your server received it</AlertTitle>
        <AlertDescription>
          It answered {found.last_response_status} in {attempt?.duration_ms ?? 0} ms.
        </AlertDescription>
      </Alert>
    );
  }
  return (
    <Alert variant="destructive" data-testid="test-outcome">
      <AlertCircle />
      <AlertTitle>{found.last_response_status ? `Your server answered ${found.last_response_status}` : "Your server did not answer"}</AlertTitle>
      <AlertDescription>
        <p>{deliveryProblem(found.last_response_status, found.last_error)}</p>
        {(attempt?.response_body || attempt?.error) && (
          <pre className="bg-muted text-foreground mt-2 max-h-32 w-full overflow-auto rounded-lg p-3 text-xs whitespace-pre-wrap">
            {attempt.response_body || attempt.error}
          </pre>
        )}
      </AlertDescription>
    </Alert>
  );
}
