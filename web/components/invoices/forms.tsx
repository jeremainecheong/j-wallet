"use client";

import { useActionState, useEffect, useState } from "react";
import { toast } from "sonner";
import { cancelInvoice, recordPayment, remindCustomer, removePayment, reschedule, saveInvoiceSettings, type Changed } from "@/app/(merchant)/dashboard/invoices/actions";
import { Form } from "@/components/Form";
import { Bell, Loader2, Settings } from "@/components/icons";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { restMoney } from "@/lib/merchant/format";
import { noun, type Invoice, type InvoiceSettings } from "@/lib/merchant/invoices";
import { minorToDecimal } from "@/lib/ops/format";

// A dialog around one form, which closes and says so when it worked.
function useFormDialog<T extends object>(state: ActionResult<T>, pending: boolean, done: string) {
  const dialog = useDialogState(state, pending);
  const [handled, setHandled] = useState(state);
  if (state !== handled) {
    setHandled(state);
    if (state?.ok) dialog.close();
  }
  useEffect(() => {
    if (state?.ok) toast.success(done);
  }, [state, done]);
  return dialog;
}

const Submit = ({ pending, children, ...props }: React.ComponentProps<typeof Button> & { pending: boolean }) => (
  <Button type="submit" disabled={pending} {...props}>
    {pending && <Loader2 className="animate-spin" />}
    {children}
  </Button>
);

export function RemindButton({ invoice }: { invoice: Invoice }) {
  const [state, action, pending] = useToastAction(remindCustomer, `Reminder sent to ${invoice.customer_email}`);
  return (
    <form action={action} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="id" value={invoice.id} />
      <Submit pending={pending} variant="outline" className="w-full">
        {!pending && <Bell />} Send a reminder
      </Submit>
      {state && !state.ok && (
        <span role="alert" className="text-destructive text-xs">
          {state.error}
        </span>
      )}
    </form>
  );
}

const METHODS = [
  ["bank_transfer", "Bank transfer"],
  ["cash", "Cash"],
  ["cheque", "Cheque"],
  ["other", "Other"],
];

export function RecordPaymentDialog({ invoice, today }: { invoice: Invoice; today: string }) {
  const [state, submit, pending] = useActionState(recordPayment, null);
  const action = useRequestKey(state, submit);
  const dialog = useFormDialog(state, pending, "Payment recorded");
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">Record a payment</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Paid another way?</DialogTitle>
            <DialogDescription>Count money you were given directly. {restMoney(invoice.amount_remaining, invoice.currency)} is left to pay.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={invoice.id} />
          <input type="hidden" name="currency" value={invoice.currency} />
          <input type="hidden" name="remaining" value={invoice.amount_remaining} />
          <div className="grid grid-cols-2 gap-3">
            <div className="grid gap-2">
              <Label htmlFor="payment-amount">Amount ({invoice.currency.toUpperCase()})</Label>
              <Input
                id="payment-amount"
                name="amount"
                inputMode="decimal"
                autoComplete="off"
                className="tabular"
                defaultValue={minorToDecimal(String(invoice.amount_remaining), invoice.currency.toUpperCase())}
                required
              />
            </div>
            <div className="grid gap-2">
              <Label htmlFor="payment-day">Day</Label>
              <Input id="payment-day" name="paidOn" type="date" defaultValue={today} max={today} required />
            </div>
          </div>
          <fieldset className="grid grid-cols-2 gap-2">
            <legend className="mb-2 text-sm font-medium">How</legend>
            {METHODS.map(([value, label], index) => (
              <label key={value} className="has-checked:border-primary has-checked:bg-primary/5 has-focus-visible:ring-ring/50 cursor-pointer rounded-xl border p-3 text-sm font-medium has-focus-visible:ring-[3px]">
                <input type="radio" name="method" value={value} defaultChecked={index === 0} className="sr-only" />
                {label}
              </label>
            ))}
          </fieldset>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Submit pending={pending}>Record payment</Submit>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

export function RemovePaymentButton({ invoiceId, paymentId }: { invoiceId: string; paymentId: string }) {
  const [state, action, pending] = useToastAction<{ invoice: Invoice }>(removePayment, "Payment removed");
  return (
    <form action={action}>
      <input type="hidden" name="id" value={invoiceId} />
      <input type="hidden" name="paymentId" value={paymentId} />
      <Submit pending={pending} variant="ghost" size="sm">
        Remove
      </Submit>
      {state && !state.ok && <p className="text-destructive text-xs">{state.error}</p>}
    </form>
  );
}

export function RescheduleDialog({ invoice, today }: { invoice: Invoice; today: string }) {
  const [state, action, pending] = useActionState<Changed, FormData>(reschedule, null);
  const dialog = useFormDialog(state, pending, "Saved");
  const quote = invoice.kind === "quote";
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">Change date</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>{quote ? "Keep it open for longer" : "Move the due date"}</DialogTitle>
            <DialogDescription>The customer sees the new date the next time they open it. We do not email them about it.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={invoice.id} />
          <div className="grid gap-2">
            <Label htmlFor="new-date">{quote ? "Open until" : "Due"}</Label>
            <Input id="new-date" name="dueOn" type="date" min={today} defaultValue={invoice.due_on < today ? today : invoice.due_on} required />
          </div>
          <div className="flex items-center justify-between gap-4">
            <Label htmlFor="keep-reminding">{quote ? "Once accepted, remind them to pay" : "Remind them by email"}</Label>
            <Switch id="keep-reminding" name="remind" defaultChecked={invoice.remind} />
          </div>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Submit pending={pending}>Save</Submit>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

export function CancelDialog({ invoice }: { invoice: Invoice }) {
  const [state, action, pending] = useActionState<Changed, FormData>(cancelInvoice, null);
  const dialog = useFormDialog(state, pending, `${invoice.number} is cancelled`);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="ghost">Cancel {noun(invoice)}</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Cancel {invoice.number}?</DialogTitle>
            <DialogDescription>
              {invoice.kind === "quote" ? "The customer can no longer accept it." : "The customer can no longer pay it."} This cannot be undone, and it keeps its number.
              {invoice.amount_paid > 0 && ` The ${restMoney(invoice.amount_paid, invoice.currency)} already paid stays with you until you refund it.`}
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={invoice.id} />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="button" variant="outline" onClick={dialog.close} disabled={pending}>
              Keep it
            </Button>
            <Submit pending={pending} variant="destructive">
              Cancel {noun(invoice)}
            </Submit>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function InvoiceSettingsDialog({ settings }: { settings: InvoiceSettings }) {
  const [state, action, pending] = useActionState<ActionResult, FormData>(saveInvoiceSettings, null);
  const dialog = useFormDialog(state, pending, "Saved. New invoices start with this.");
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">
          <Settings /> Defaults
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>What new invoices start with</DialogTitle>
            <DialogDescription>You can still change it on each one.</DialogDescription>
          </DialogHeader>
          <div className="grid gap-2">
            <Label htmlFor="shop-address">Your address, printed on every invoice</Label>
            <Textarea id="shop-address" name="address" defaultValue={settings.address} maxLength={300} rows={2} />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="usual-note">Note</Label>
            <Textarea id="usual-note" name="note" defaultValue={settings.note} maxLength={1000} rows={2} />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="usual-days">Days to pay</Label>
            <Input id="usual-days" name="dueDays" inputMode="numeric" className="tabular max-w-28" defaultValue={settings.due_days} required />
          </div>
          <div className="flex items-center justify-between gap-4">
            <Label htmlFor="usual-remind">Remind customers by email</Label>
            <Switch id="usual-remind" name="remind" defaultChecked={settings.remind} />
          </div>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Submit pending={pending}>Save</Submit>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
