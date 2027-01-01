"use client";

import { useState } from "react";
import { createDiscount, stopDiscount } from "@/app/(merchant)/dashboard/discounts/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus, Tag } from "@/components/icons";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { endOfDay, offText, rulesText, tidyCode, type Discount, type Terms } from "@/lib/merchant/discounts";
import { parseMoney } from "@/lib/money";
import { cn } from "@/lib/utils";

const CURRENCY = "USD";
const KINDS = [
  { value: "percent", label: "A percentage", hint: "20% off" },
  { value: "amount", label: "An amount", hint: "$5 off" },
] as const;

export function NewDiscountDialog() {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button>
          <Plus /> New code
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DiscountForm onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function DiscountForm({ onDone }: { onDone: () => void }) {
  const [state, create, pending] = useToastAction(createDiscount, ({ discount: { code } }) => {
    onDone();
    return `${code} is working`;
  });
  return (
    <Form action={useRequestKey(state, create)} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>New discount code</DialogTitle>
        <DialogDescription>Customers type it when they pay: at your checkout, on a payment link or at the till.</DialogDescription>
      </DialogHeader>
      <Fields />
      <FormError state={state} />
      <DialogFooter>
        <Button type="submit" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Start the code
        </Button>
      </DialogFooter>
    </Form>
  );
}

function Fields() {
  const [kind, setKind] = useState<Terms["kind"]>("percent");
  const [once, setOnce] = useState(false);
  const [typed, setTyped] = useState({ code: "", percent: "", amount: "", min_spend: "", max_uses: "", until: "" });
  const field = (name: keyof typeof typed) => ({
    id: `discount-${name}`,
    name,
    value: typed[name],
    autoComplete: "off",
    className: "h-11",
    onChange: (event: React.ChangeEvent<HTMLInputElement>) => setTyped((all) => ({ ...all, [name]: event.target.value })),
  });
  const minor = (value: string) => Number(parseMoney(value, CURRENCY)?.amountMinor ?? 0);
  const terms: Terms = {
    kind,
    currency: CURRENCY,
    percent_bps: Math.round(Number(typed.percent) * 100) || 0,
    amount: minor(typed.amount),
    min_spend: minor(typed.min_spend),
    max_uses: Number(typed.max_uses) || null,
    once_per_customer: once,
  };
  const ready = kind === "percent" ? terms.percent_bps : terms.amount;
  return (
    <>
      <div className="grid gap-2">
        <Label htmlFor="discount-code">Code</Label>
        <Input {...field("code")} maxLength={24} placeholder="SPRING20" autoCapitalize="characters" spellCheck={false} className="h-11 uppercase placeholder:normal-case" required />
      </div>
      <fieldset className="grid grid-cols-2 gap-2">
        <legend className="mb-2 text-sm font-medium">What does it take off?</legend>
        {KINDS.map(({ value, label, hint }) => (
          <label
            key={value}
            className={cn(
              "has-focus-visible:ring-ring/50 cursor-pointer rounded-2xl border p-3 has-focus-visible:ring-[3px]",
              kind === value ? "border-primary bg-primary/5" : "hover:bg-muted/60",
            )}
          >
            <input type="radio" name="kind" value={value} checked={kind === value} onChange={() => setKind(value)} className="sr-only" />
            <span className="block text-sm font-medium">{label}</span>
            <span className="text-muted-foreground block text-xs">{hint}</span>
          </label>
        ))}
      </fieldset>
      <div className="grid grid-cols-2 items-end gap-3 big-text:grid-cols-1">
        {kind === "percent" ? (
          <div className="grid gap-2">
            <Label htmlFor="discount-percent">Percent off</Label>
            <Input {...field("percent")} type="number" inputMode="decimal" min={1} max={90} step="any" placeholder="20" required />
          </div>
        ) : (
          <div className="grid gap-2">
            <Label htmlFor="discount-amount">Amount off ({CURRENCY})</Label>
            <Input {...field("amount")} inputMode="decimal" placeholder="5.00" required />
          </div>
        )}
        <div className="grid gap-2">
          <Label htmlFor="discount-min_spend">Orders from ({CURRENCY})</Label>
          <Input {...field("min_spend")} inputMode="decimal" placeholder="Any order" />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="discount-max_uses">How many uses</Label>
          <Input {...field("max_uses")} inputMode="numeric" placeholder="No limit" />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="discount-until">Last day</Label>
          <Input {...field("until")} type="date" />
        </div>
      </div>
      <div className="flex items-center justify-between gap-4">
        <Label htmlFor="discount-once" className="block font-normal">
          <span className="block font-medium">Once per customer</span>
          <span className="text-muted-foreground mt-0.5 block text-sm leading-5">They sign in to use it.</span>
        </Label>
        <Switch id="discount-once" name="once_per_customer" checked={once} onCheckedChange={setOnce} />
      </div>
      <input type="hidden" name="currency" value={CURRENCY} />
      <input type="hidden" name="expires_at" value={endOfDay(typed.until) ?? ""} />
      <p className="bg-muted/60 flex items-center gap-3 rounded-2xl px-4 py-3 text-sm" aria-live="polite" data-testid="discount-preview">
        <Tag className="size-5 shrink-0" aria-hidden />
        <span className="min-w-0">
          <span className="block font-medium break-all">{tidyCode(typed.code) || "Your code"}{ready ? `: ${offText(terms)}` : ""}</span>
          <span className="text-muted-foreground block">{rulesText(terms)}</span>
        </span>
      </p>
    </>
  );
}

export function StopDiscountDialog({ discount }: { discount: Discount }) {
  const [state, action, pending] = useToastAction(stopDiscount, `${discount.code} no longer works`);
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline" aria-label={`Stop ${discount.code}`}>
          Stop
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Stop {discount.code}?</DialogTitle>
            <DialogDescription>
              Nobody can use it from now on. Orders already paid with it stay as they are. To change what a code does, stop it and start it again with new terms.
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={discount.id} />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Stop the code
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
