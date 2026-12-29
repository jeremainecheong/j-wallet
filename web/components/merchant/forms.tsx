"use client";

import { Form } from "@/components/Form";
import { Check, Copy, ExternalLink, Loader2, Plus, RotateCcw, Send, Undo2, X } from "@/components/icons";
import Link from "next/link";
import { useActionState, useEffect, useState, useSyncExternalStore } from "react";

const noSubscribe = () => () => {};
import { toast } from "sonner";
import {
  changeOrder,
  createOrder,
  createWebhook,
  disableWebhook,
  refundOrder,
  resendWebhook,
} from "@/app/(merchant)/dashboard/actions";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { cardStatus } from "@/lib/merchant/words";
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

export function CopyButton({ value, label = "Copy" }: { value: string; label?: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <Button
      type="button"
      variant="outline"
      size="sm"
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(value);
          setCopied(true);
          setTimeout(() => setCopied(false), 1500);
        } catch {
          toast.error("Could not copy. Select the text and copy it instead.");
        }
      }}
    >
      {copied ? <Check /> : <Copy />} {copied ? "Copied" : label}
    </Button>
  );
}

export function CheckoutLink({ orderId }: { orderId: string }) {
  const origin = useSyncExternalStore(
    noSubscribe,
    () => window.location.origin,
    () => "",
  );
  const href = `/checkout/${orderId}`;
  return (
    <div className="flex flex-wrap items-center gap-2">
      <code className="bg-muted min-w-0 flex-1 truncate rounded-md border px-3 py-2 font-mono text-xs">{`${origin}${href}`}</code>
      <CopyButton value={`${origin}${href}`} label="Copy link" />
      <Button asChild size="sm" variant="outline">
        <Link href={href} target="_blank">
          <ExternalLink /> Open
        </Link>
      </Button>
    </div>
  );
}

export function NewOrderDialog() {
  const [state, submit, pending] = useActionState(createOrder, null);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
  const [intent, setIntent] = useState("capture");
  // Each new order starts from the defaults, like the rest of the form.
  const [shownFor, setShownFor] = useState(state);
  if (dialog.shown?.ok && shownFor !== state) {
    setShownFor(state);
    setIntent("capture");
  }
  const created = dialog.shown?.ok ? dialog.shown.order : null;

  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button>
          <Plus /> New order
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        {created ? (
          <div className="grid grid-cols-1 gap-4">
            <DialogHeader>
              <DialogTitle>Order created</DialogTitle>
              <DialogDescription>Send the buyer this link. They can pay with their jwallet balance or a card.</DialogDescription>
            </DialogHeader>
            <CheckoutLink orderId={created.id} />
            <DialogFooter>
              <Button asChild variant="outline">
                <Link href={`/dashboard/orders/${created.id}`}>View order</Link>
              </Button>
              <Button onClick={dialog.close}>Done</Button>
            </DialogFooter>
          </div>
        ) : (
          <Form action={action} className="grid gap-4">
            <DialogHeader>
              <DialogTitle>New order</DialogTitle>
              <DialogDescription>You get a link to send. The buyer opens it and pays.</DialogDescription>
            </DialogHeader>
            <div className="grid gap-2">
              <Label htmlFor="order-amount">Amount in US dollars</Label>
              <div className="relative">
                <span className="text-muted-foreground pointer-events-none absolute top-1/2 left-3 -translate-y-1/2" aria-hidden>
                  $
                </span>
                <Input id="order-amount" name="amount" inputMode="decimal" autoComplete="off" placeholder="25.00" className="tabular pl-7" autoFocus required />
              </div>
              <input type="hidden" name="currency" value="USD" />
            </div>
            <div className="grid gap-2">
              <Label htmlFor="order-reference">What is it for? (optional)</Label>
              <Input id="order-reference" name="reference" autoComplete="off" placeholder="Birthday cake, or INV-1001" maxLength={200} aria-describedby="order-reference-hint" />
              <p id="order-reference-hint" className="text-muted-foreground text-xs">
                The buyer sees this too.
              </p>
            </div>
            <div className="grid gap-2">
              <Label htmlFor="order-intent">When to take the money</Label>
              <input type="hidden" name="intent" value={intent} />
              <Select value={intent} onValueChange={setIntent}>
                <SelectTrigger id="order-intent" className="w-full">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="capture">As soon as they pay</SelectItem>
                  <SelectItem value="authorize">Later, when I say so (cards only)</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Create order
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}

export function OrderActions({ orderId, canCapture, canVoid }: { orderId: string; canCapture: boolean; canVoid: boolean }) {
  const [state, submit, pending] = useActionState(changeOrder, null);
  const action = useRequestKey(state, submit);
  useEffect(() => {
    if (state?.ok) toast.success(cardStatus(state.payment.status));
  }, [state]);
  if (!canCapture && !canVoid) return null;
  return (
    <Form action={action} className="space-y-3">
      <input type="hidden" name="orderId" value={orderId} />
      <div className="flex flex-wrap gap-2">
        {canCapture && (
          <Button type="submit" name="action" value="capture" disabled={pending}>
            {pending ? <Loader2 className="animate-spin" /> : <Check />} Take the money
          </Button>
        )}
        {canVoid && (
          <Button type="submit" name="action" value="void" variant="outline" disabled={pending}>
            <X /> Release the card
          </Button>
        )}
      </div>
      <FormError state={state} />
    </Form>
  );
}

export function RefundDialog({ orderId, currency, remaining }: { orderId: string; currency: string; remaining: string }) {
  const [state, submit, pending] = useActionState(refundOrder, null);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
  const [handled, setHandled] = useState(state);
  if (state !== handled) {
    setHandled(state);
    if (state?.ok) dialog.close();
  }
  useEffect(() => {
    if (state?.ok) toast.success(state.refund.status === "pending" ? "Refund sent. The bank confirms it shortly." : "Refunded");
  }, [state]);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">
          <Undo2 /> Refund
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <Form action={action} className="grid gap-4">
          <DialogHeader>
            <DialogTitle>Refund this order</DialogTitle>
            <DialogDescription>Up to {remaining} can still be refunded. Leave the amount blank to refund all of it.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="orderId" value={orderId} />
          <input type="hidden" name="currency" value={currency} />
          <div className="grid gap-2">
            <Label htmlFor="refund-amount">Amount ({currency.toUpperCase()})</Label>
            <Input id="refund-amount" name="amount" inputMode="decimal" placeholder="All" className="tabular" />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="refund-reason">Reason (optional)</Label>
            <Input id="refund-reason" name="reason" autoComplete="off" placeholder="Arrived damaged" maxLength={200} />
          </div>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Refund
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

const EVENT_CHOICES = ["*", "order.completed", "payment.succeeded", "payment.failed", "refund.succeeded", "refund.failed"];

export function NewWebhookDialog() {
  const [state, submit, pending] = useActionState(createWebhook, null);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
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
          <div className="grid gap-4">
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
              {EVENT_CHOICES.map((event) => (
                <label key={event} className="flex items-center gap-2 text-sm">
                  <input type="checkbox" name="events" value={event} defaultChecked={event === "*"} className="accent-primary size-4" />
                  <span className="font-mono text-xs">{event === "*" ? "* (every event)" : event}</span>
                </label>
              ))}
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
  const [state, action, pending] = useActionState(disableWebhook, null);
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

export function ResendButton({ endpointId, eventId }: { endpointId: string; eventId: string }) {
  const [state, action, pending] = useActionState(resendWebhook, null);
  return (
    <Form action={action} className="inline-flex items-center gap-2">
      <input type="hidden" name="endpointId" value={endpointId} />
      <input type="hidden" name="eventId" value={eventId} />
      <Button type="submit" size="sm" variant="ghost" disabled={pending} aria-label="Resend">
        {pending ? <Loader2 className="animate-spin" /> : state?.ok ? <Check /> : <Send />}
      </Button>
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
    </Form>
  );
}

export function RetryLink() {
  return (
    <Button variant="outline" size="sm" onClick={() => window.location.reload()}>
      <RotateCcw /> Try again
    </Button>
  );
}
