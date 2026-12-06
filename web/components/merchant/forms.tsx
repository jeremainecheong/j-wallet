"use client";

import { AlertCircle, Check, Copy, ExternalLink, Loader2, Plus, RotateCcw, Send, Undo2, X } from "@/components/icons";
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
  signIn,
  type ActionResult,
} from "@/app/(merchant)/dashboard/actions";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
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

function FormError({ state }: { state: ActionResult<object> }) {
  if (!state || state.ok) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle>{state.retry ? "We could not confirm this" : "That did not go through"}</AlertTitle>
      <AlertDescription>
        {state.error}
        {state.retry && " Submitting again is safe; it will not happen twice."}
      </AlertDescription>
    </Alert>
  );
}

// A fresh idempotency key per request: kept while the outcome is unknown so a
// retry replays, replaced once the API answered definitely. Made on submit so
// prerendering never sees a random value.
function useRequestKey(state: ActionResult<object>, action: (form: FormData) => void) {
  const [key, setKey] = useState<string | null>(null);
  const [seen, setSeen] = useState(state);
  if (state !== seen) {
    setSeen(state);
    if (state && (state.ok || !state.retry)) setKey(null);
  }
  return (form: FormData) => {
    const current = key ?? crypto.randomUUID();
    if (!key) setKey(current);
    form.set("idempotencyKey", current);
    action(form);
  };
}

// Dialogs keep their action state after closing; opening again starts fresh
// by hiding the state that was showing when the dialog closed.
function useDialogState<T>(state: T, pending: boolean) {
  const [open, setOpen] = useState(false);
  const [dismissed, setDismissed] = useState<T | null>(null);
  const onOpenChange = (next: boolean) => {
    if (pending) return;
    if (!next) setDismissed(state);
    setOpen(next);
  };
  return { open, onOpenChange, shown: state === dismissed ? null : state, close: () => onOpenChange(false) };
}

export function MerchantSignIn() {
  const [state, action, pending] = useActionState(signIn, null);
  return (
    <Card className="mx-auto w-full max-w-md">
      <CardHeader>
        <CardTitle className="text-xl">Sign in to the dashboard</CardTitle>
        <CardDescription>
          Paste your secret API key. It stays in an httpOnly cookie on this server and is never sent to your browser&apos;s
          JavaScript. Create one with <code className="font-mono text-xs">rails jwallet:merchant</code>.
        </CardDescription>
      </CardHeader>
      <form action={action}>
        <CardContent className="space-y-3">
          <div className="grid gap-2">
            <Label htmlFor="merchant-key">Secret key</Label>
            <Input id="merchant-key" name="key" type="password" placeholder="sk_test_…" autoComplete="off" className="font-mono" required />
          </div>
          <FormError state={state} />
        </CardContent>
        <CardFooter className="mt-6">
          <Button type="submit" className="w-full" disabled={pending}>
            {pending && <Loader2 className="animate-spin" />}
            Sign in
          </Button>
        </CardFooter>
      </form>
    </Card>
  );
}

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
          <div className="grid gap-4">
            <DialogHeader>
              <DialogTitle>Order created</DialogTitle>
              <DialogDescription>Send the buyer this checkout link. They can pay with their J-Wallet balance or a card.</DialogDescription>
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
          <form action={action} className="grid gap-4">
            <DialogHeader>
              <DialogTitle>New order</DialogTitle>
              <DialogDescription>Creates an order the buyer pays through J-Wallet checkout.</DialogDescription>
            </DialogHeader>
            <div className="grid grid-cols-[1fr_6rem] gap-3">
              <div className="grid gap-2">
                <Label htmlFor="order-amount">Amount</Label>
                <Input id="order-amount" name="amount" inputMode="decimal" placeholder="25.00" className="tabular" required />
              </div>
              <div className="grid gap-2">
                <Label htmlFor="order-currency">Currency</Label>
                <Input id="order-currency" name="currency" defaultValue="USD" maxLength={3} className="uppercase" />
              </div>
            </div>
            <div className="grid gap-2">
              <Label htmlFor="order-reference">Your reference (optional)</Label>
              <Input id="order-reference" name="reference" placeholder="INV-1001" maxLength={200} />
            </div>
            <div className="grid gap-2">
              <Label htmlFor="order-intent">When to take the money</Label>
              <input type="hidden" name="intent" value={intent} />
              <Select value={intent} onValueChange={setIntent}>
                <SelectTrigger id="order-intent" className="w-full">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="capture">At payment (capture)</SelectItem>
                  <SelectItem value="authorize">Later, when I capture (card only)</SelectItem>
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
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

export function OrderActions({ orderId, canCapture, canVoid }: { orderId: string; canCapture: boolean; canVoid: boolean }) {
  const [state, submit, pending] = useActionState(changeOrder, null);
  const action = useRequestKey(state, submit);
  useEffect(() => {
    if (state?.ok) toast.success(`Card payment is now ${state.payment.status.replace(/_/g, " ")}`);
  }, [state]);
  if (!canCapture && !canVoid) return null;
  return (
    <form action={action} className="space-y-3">
      <input type="hidden" name="orderId" value={orderId} />
      <div className="flex flex-wrap gap-2">
        {canCapture && (
          <Button type="submit" name="action" value="capture" disabled={pending}>
            {pending ? <Loader2 className="animate-spin" /> : <Check />} Capture
          </Button>
        )}
        {canVoid && (
          <Button type="submit" name="action" value="void" variant="outline" disabled={pending}>
            <X /> Void authorization
          </Button>
        )}
      </div>
      <FormError state={state} />
    </form>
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
    if (state?.ok) toast.success(state.refund.status === "pending" ? "Refund started; the card network confirms it shortly" : "Refunded");
  }, [state]);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">
          <Undo2 /> Refund
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <form action={action} className="grid gap-4">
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
            <Label htmlFor="refund-reason">Reason</Label>
            <Input id="refund-reason" name="reason" defaultValue="requested_by_customer" />
          </div>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Refund
            </Button>
          </DialogFooter>
        </form>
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
          <form action={action} className="grid gap-4">
            <DialogHeader>
              <DialogTitle>Add a webhook endpoint</DialogTitle>
              <DialogDescription>J-Wallet signs every delivery and retries failures with backoff.</DialogDescription>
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
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

export function DisableWebhookButton({ endpointId }: { endpointId: string }) {
  const [state, action, pending] = useActionState(disableWebhook, null);
  return (
    <form action={action} className="flex items-center gap-2">
      <input type="hidden" name="endpointId" value={endpointId} />
      <Button type="submit" size="sm" variant="outline" disabled={pending}>
        {pending ? <Loader2 className="animate-spin" /> : <X />} Disable
      </Button>
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
    </form>
  );
}

export function ResendButton({ endpointId, eventId }: { endpointId: string; eventId: string }) {
  const [state, action, pending] = useActionState(resendWebhook, null);
  return (
    <form action={action} className="inline-flex items-center gap-2">
      <input type="hidden" name="endpointId" value={endpointId} />
      <input type="hidden" name="eventId" value={eventId} />
      <Button type="submit" size="sm" variant="ghost" disabled={pending} aria-label="Resend">
        {pending ? <Loader2 className="animate-spin" /> : state?.ok ? <Check /> : <Send />}
      </Button>
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
    </form>
  );
}

export function RetryLink() {
  return (
    <Button variant="outline" size="sm" onClick={() => window.location.reload()}>
      <RotateCcw /> Try again
    </Button>
  );
}
