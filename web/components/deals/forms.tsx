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
import { costPercent, dealName, dealText, packProblem, packTerms, plain, problemWith, type Deal } from "@/lib/merchant/deals";
import { parseMoney } from "@/lib/money";
import { cn } from "@/lib/utils";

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

const KINDS = [
  { value: "money", label: "Money", hint: "Pay $50, get $55" },
  { value: "item", label: "Something you sell", hint: "10 visits for the price of 9" },
] as const;

function DealForm({ onDone }: { onDone: () => void }) {
  const [kind, setKind] = useState<(typeof KINDS)[number]["value"]>("money");
  const [typed, setTyped] = useState({ price: "50", value: "55", item: "", one: "", pieces: "10", paid_pieces: "9" });
  const [state, create, pending] = useToastAction(createDeal, ({ deal }) => {
    onDone();
    return `${dealName(deal)} is on sale`;
  });
  const field = (name: keyof typeof typed) => ({
    id: `deal-${name}`,
    name,
    value: typed[name],
    autoComplete: "off",
    className: "h-11",
    required: true,
    "aria-describedby": "deal-preview",
    onChange: (event: React.ChangeEvent<HTMLInputElement>) => setTyped((all) => ({ ...all, [name]: event.target.value })),
  });
  const minor = (value: string) => Number(parseMoney(value, CURRENCY)?.amountMinor ?? 0);
  const item = kind === "item" ? { name: typed.item.trim(), pieces: Number(typed.pieces), paid_pieces: Number(typed.paid_pieces) } : null;
  const terms = item
    ? packTerms({ currency: CURRENCY, one: minor(typed.one), ...item })
    : { currency: CURRENCY, price: minor(typed.price), value: minor(typed.value) };
  const problem = item ? packProblem(item, minor(typed.one), CURRENCY) : problemWith(terms);
  return (
    <Form action={useRequestKey(state, create)} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>New deal</DialogTitle>
        <DialogDescription>Customers pay once and spend it at your shop, a little each visit.</DialogDescription>
      </DialogHeader>
      <fieldset className="grid grid-cols-2 gap-2 big-text:grid-cols-1">
        <legend className="mb-2 text-sm font-medium">What do they pay ahead for?</legend>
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
      {item ? (
        <div className="grid grid-cols-2 items-end gap-3 big-text:grid-cols-1">
          <Field name="item" label="What is it?">
            <Input {...field("item")} maxLength={60} placeholder="Haircut" />
          </Field>
          <Field name="one" label={`Price of one, tax included (${CURRENCY})`}>
            <Input {...field("one")} inputMode="decimal" placeholder="5.00" />
          </Field>
          <Field name="pieces" label="They get">
            <Input {...field("pieces")} inputMode="numeric" maxLength={2} />
          </Field>
          <Field name="paid_pieces" label="For the price of">
            <Input {...field("paid_pieces")} inputMode="numeric" maxLength={2} />
          </Field>
        </div>
      ) : (
        <div className="grid grid-cols-2 items-end gap-3 big-text:grid-cols-1">
          <Field name="price" label={`They pay (${CURRENCY})`}>
            <Input {...field("price")} inputMode="decimal" />
          </Field>
          <Field name="value" label={`They get (${CURRENCY})`}>
            <Input {...field("value")} inputMode="decimal" />
          </Field>
        </div>
      )}
      <input type="hidden" name="currency" value={CURRENCY} />
      <p id="deal-preview" className="bg-muted/60 flex items-center gap-3 rounded-2xl px-4 py-3 text-sm" aria-live="polite" data-testid="deal-preview">
        <Wallet className="size-5 shrink-0" aria-hidden />
        <span className="min-w-0">
          <span className="block font-medium break-words">{problem ?? dealName({ ...terms, item })}</span>
          {!problem && (
            <span className="text-muted-foreground block text-pretty">
              {item && `${dealText(terms)}. They can spend it on anything you sell. `}
              The {plain(terms.value - terms.price, CURRENCY)} extra is yours to give, like {costPercent(terms)}% off.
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

function Field({ name, label, children }: { name: string; label: string; children: React.ReactNode }) {
  return (
    <div className="grid gap-2">
      <Label htmlFor={`deal-${name}`}>{label}</Label>
      {children}
    </div>
  );
}

export function StopDealDialog({ deal }: { deal: Deal }) {
  const [state, action, pending] = useToastAction(stopDeal, `${dealName(deal)} is off sale`);
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm" variant="ghost" className="bg-[#fff]/55 text-[#161a17] hover:bg-[#fff] hover:text-[#161a17] dark:hover:bg-[#fff]" aria-label={`Stop ${dealName(deal)}`}>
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
