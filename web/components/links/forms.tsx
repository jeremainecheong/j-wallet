"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { changePaymentLink, createPaymentLink } from "@/app/(merchant)/dashboard/actions";
import { Loader2, Plus } from "@/components/icons";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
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
import { Textarea } from "@/components/ui/textarea";
import type { PaymentLink } from "@/lib/merchant/api";
import { useAction } from "@/lib/reach";
import { cn } from "@/lib/utils";
import { ShareLink } from "./ShareLink";

const PRICING = [
  { value: "fixed", label: "One price", hint: "Everyone pays the same" },
  { value: "open", label: "Buyer chooses", hint: "For tips and donations" },
] as const;

export function NewLinkDialog() {
  const [state, submit, pending] = useAction(createPaymentLink);
  const action = useRequestKey(state, submit);
  const dialog = useDialogState(state, pending);
  const made = dialog.shown?.ok ? dialog.shown : null;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button>
          <Plus /> New link
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        {made ? (
          <div className="grid grid-cols-1 gap-5">
            <DialogHeader>
              <DialogTitle>{made.link.title} is on sale</DialogTitle>
              <DialogDescription>Send the link, or print the code and put it on the counter.</DialogDescription>
            </DialogHeader>
            <ShareLink url={made.url} title={made.link.title} />
            <DialogFooter>
              <Button asChild variant="outline">
                <Link href={`/dashboard/links/${made.link.id}`}>View link</Link>
              </Button>
              <Button onClick={dialog.close}>Done</Button>
            </DialogFooter>
          </div>
        ) : (
          <form action={action} className="grid gap-5">
            <DialogHeader>
              <DialogTitle>New payment link</DialogTitle>
              <DialogDescription>Sell one thing at its own address. The price cannot be changed later.</DialogDescription>
            </DialogHeader>
            <LinkFields />
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Create link
              </Button>
            </DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}

// React empties a form after each submit, so what was typed is kept here for a second try.
function LinkFields() {
  const [pricing, setPricing] = useState<"fixed" | "open">("fixed");
  const [typed, setTyped] = useState<Record<string, string>>({});
  const field = (name: string) => ({
    id: `link-${name}`,
    name,
    value: typed[name] ?? "",
    onChange: (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setTyped((all) => ({ ...all, [name]: event.target.value })),
  });
  const money = { inputMode: "decimal" as const, className: "tabular", autoComplete: "off" };
  return (
    <>
      <div className="grid gap-2">
        <Label htmlFor="link-title">What are you selling?</Label>
        <Input {...field("title")} placeholder="Pottery class" maxLength={80} autoComplete="off" required />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="link-description">Description (optional)</Label>
        <Textarea {...field("description")} placeholder="Two hours, with clay and firing." maxLength={280} />
      </div>
      <fieldset className="grid grid-cols-2 gap-2">
        <legend className="mb-2 text-sm font-medium">Price</legend>
        {PRICING.map(({ value, label, hint }) => (
          <label
            key={value}
            className={cn(
              "has-focus-visible:ring-ring/50 cursor-pointer rounded-2xl border p-3 has-focus-visible:ring-[3px]",
              pricing === value ? "border-primary bg-primary/5" : "hover:bg-muted/60",
            )}
          >
            <input type="radio" name="pricing" value={value} checked={pricing === value} onChange={() => setPricing(value)} className="sr-only" />
            <span className="block text-sm font-medium">{label}</span>
            <span className="text-muted-foreground block text-xs">{hint}</span>
          </label>
        ))}
      </fieldset>
      <div className="grid grid-cols-2 gap-3">
        {pricing === "fixed" ? (
          <div className="grid gap-2">
            <Label htmlFor="link-amount">Amount (USD)</Label>
            <Input {...field("amount")} {...money} placeholder="65.00" required />
          </div>
        ) : (
          <>
            <div className="grid gap-2">
              <Label htmlFor="link-suggested">Start at (USD)</Label>
              <Input {...field("suggested")} {...money} placeholder="5.00" />
            </div>
            <div className="grid gap-2">
              <Label htmlFor="link-minimum">At least (USD)</Label>
              <Input {...field("minimum")} {...money} placeholder="0.50" />
            </div>
          </>
        )}
        <div className={cn("grid gap-2", pricing === "open" && "col-span-2")}>
          <Label htmlFor="link-quantity">How many? (optional)</Label>
          <Input {...field("quantity")} inputMode="numeric" className="tabular" placeholder="No limit" autoComplete="off" />
        </div>
      </div>
      <input type="hidden" name="currency" value="USD" />
    </>
  );
}

export function EditLinkDialog({ link }: { link: PaymentLink }) {
  const [state, action, pending] = useAction(changePaymentLink);
  const dialog = useDialogState(state, pending);
  const [handled, setHandled] = useState(state);
  if (state !== handled) {
    setHandled(state);
    if (state?.ok) dialog.close();
  }
  useEffect(() => {
    if (state?.ok) toast.success("Saved");
  }, [state]);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="outline">Edit</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Edit this link</DialogTitle>
            <DialogDescription>Its address and printed codes keep working. To change the price, make a new link.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="linkId" value={link.id} />
          <div className="grid gap-2">
            <Label htmlFor="edit-link-title">What are you selling?</Label>
            <Input id="edit-link-title" name="title" defaultValue={link.title} maxLength={80} autoComplete="off" required />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="edit-link-description">Description (optional)</Label>
            <Textarea id="edit-link-description" name="description" defaultValue={link.description} maxLength={280} />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="edit-link-quantity">How many in total, sold ones included (optional)</Label>
            <Input
              id="edit-link-quantity"
              name="quantity"
              inputMode="numeric"
              className="tabular"
              defaultValue={link.quantity ?? ""}
              placeholder="No limit"
              autoComplete="off"
            />
          </div>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Save
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function SwitchLinkButton({ link }: { link: PaymentLink }) {
  const [state, action, pending] = useToastAction(changePaymentLink, ({ link: now }) => (now.active ? "On sale again" : "Switched off. Nobody can pay from it now."));
  return (
    <form action={action} className="flex flex-wrap items-center justify-end gap-2">
      <input type="hidden" name="linkId" value={link.id} />
      <input type="hidden" name="active" value={String(!link.active)} />
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
      <Button type="submit" variant={link.active ? "outline" : "default"} disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        {link.active ? "Switch off" : "Switch on"}
      </Button>
    </form>
  );
}
