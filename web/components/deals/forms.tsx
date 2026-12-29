"use client";

import { useState } from "react";
import { createDeal, stopDeal } from "@/app/(merchant)/dashboard/deals/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus, Wallet } from "@/components/icons";
import { FormError, useDialogState, useRequestKey } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { costPercent, dealText, plain, problemWith, type Deal } from "@/lib/merchant/deals";
import { parseMoney } from "@/lib/money";

const CURRENCY = "USD";

export function NewDealDialog() {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button>
          <Plus /> New deal
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DealForm onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function DealForm({ onDone }: { onDone: () => void }) {
  const [typed, setTyped] = useState({ price: "50", value: "55" });
  const [state, create, pending] = useToastAction(createDeal, ({ deal }) => {
    onDone();
    return `${dealText(deal)} is on sale`;
  });
  const field = (name: keyof typeof typed) => ({
    id: `deal-${name}`,
    name,
    value: typed[name],
    inputMode: "decimal" as const,
    autoComplete: "off",
    className: "h-11",
    required: true,
    "aria-describedby": "deal-preview",
    onChange: (event: React.ChangeEvent<HTMLInputElement>) => setTyped((all) => ({ ...all, [name]: event.target.value })),
  });
  const minor = (value: string) => Number(parseMoney(value, CURRENCY)?.amountMinor ?? 0);
  const terms = { currency: CURRENCY, price: minor(typed.price), value: minor(typed.value) };
  const problem = problemWith(terms);
  return (
    <Form action={useRequestKey(state, create)} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>New deal</DialogTitle>
        <DialogDescription>Customers pay once and spend it at your shop, a little each visit.</DialogDescription>
      </DialogHeader>
      <div className="grid grid-cols-2 items-end gap-3 big-text:grid-cols-1">
        <div className="grid gap-2">
          <Label htmlFor="deal-price">They pay ({CURRENCY})</Label>
          <Input {...field("price")} />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="deal-value">They get ({CURRENCY})</Label>
          <Input {...field("value")} />
        </div>
      </div>
      <input type="hidden" name="currency" value={CURRENCY} />
      <p id="deal-preview" className="bg-muted/60 flex items-center gap-3 rounded-2xl px-4 py-3 text-sm" aria-live="polite" data-testid="deal-preview">
        <Wallet className="size-5 shrink-0" aria-hidden />
        <span className="min-w-0">
          <span className="block font-medium">{problem ?? dealText(terms)}</span>
          {!problem && (
            <span className="text-muted-foreground block text-pretty">
              The {plain(terms.value - terms.price, CURRENCY)} bonus is yours to give, like {costPercent(terms)}% off.
            </span>
          )}
        </span>
      </p>
      <p className="text-muted-foreground text-sm text-pretty">
        We hold the money and add it to your balance as they spend it. It never runs out, and a refund returns the part they have not used.
      </p>
      <FormError state={state} />
      <DialogFooter>
        <Button type="submit" disabled={pending || problem !== null}>
          {pending && <Loader2 className="animate-spin" />}
          Put it on sale
        </Button>
      </DialogFooter>
    </Form>
  );
}

export function StopDealDialog({ deal }: { deal: Deal }) {
  const [state, action, pending] = useToastAction(stopDeal, `${dealText(deal)} is off sale`);
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline" aria-label={`Stop ${dealText(deal)}`}>
          Stop
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Stop selling this deal?</DialogTitle>
            <DialogDescription>
              Nobody can buy it from now on. Customers who already have it keep every cent and can go on spending it at your shop.
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="id" value={deal.id} />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Stop the deal
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
