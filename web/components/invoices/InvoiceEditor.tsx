"use client";

import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState, useTransition } from "react";
import { toast } from "sonner";
import { discardDraft, saveDraft, sendInvoice } from "@/app/(merchant)/dashboard/invoices/actions";
import { Loader2, Plus, Send, Trash } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { post } from "@/components/motion/post";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { lineAmount, type InvoiceDocument } from "@/lib/invoices/document";
import { blankLine, CURRENCY, named, previewOf, toBody, type Draft, type DraftLine, type Offered, type Problem } from "@/lib/merchant/invoiceDraft";
import type { Invoice } from "@/lib/merchant/invoices";
import { formatMoney, parseMoney } from "@/lib/money";
import { sendForm } from "@/lib/reach";
import { cn } from "@/lib/utils";
import { InvoicePaper } from "./InvoicePaper";

export type TaxChoice = { id: string; label: string };

const PAUSE_MS = 700;

// Writing an invoice or a quote beside the paper it becomes. It saves itself a moment after each change, and the answer
// brings the tax, so the total on the paper is always the one that will be charged. taxes is empty for a shop without any.
export function InvoiceEditor({ initial, invoice, shop, taxes, products }: { initial: Draft; invoice: Invoice | null; shop: InvoiceDocument["shop"]; taxes: TaxChoice[]; products: Offered[] }) {
  const router = useRouter();
  const [draft, setDraft] = useState(initial);
  const { saved, saving, problem: saveProblem, flush, id } = useSavedDraft(draft, invoice);
  const [problem, setProblem] = useState<Problem | null>(null);
  const [checking, setChecking] = useState(false);
  const [ready, setReady] = useState<Invoice | null>(null);
  const [leaving, leave] = useTransition();
  const quote = draft.kind === "quote";
  const noun = quote ? "quote" : "invoice";

  const set = <K extends keyof Draft>(field: K, value: Draft[K]) => {
    setDraft((now) => ({ ...now, [field]: value }));
    setProblem(null);
  };
  const setLine = (key: number, changes: Partial<DraftLine>) => set("lines", draft.lines.map((line) => (line.key === key ? { ...line, ...changes } : line)));
  const wrong = (field: string) => ({
    "aria-invalid": problem?.field === field || undefined,
    "aria-describedby": problem?.field === field ? "invoice-problem" : undefined,
  });

  const review = async () => {
    setChecking(true);
    const outcome = await flush();
    setChecking(false);
    if ("invoice" in outcome) return setReady(outcome.invoice);
    if ("problem" in outcome) {
      setProblem(outcome.problem);
      document.getElementById(outcome.problem.field)?.focus();
    }
  };
  // Nothing is left to write, so the back button leads to what was there before the writing.
  const leaveFor = (path: string) =>
    leave(() => {
      router.replace(path);
      router.refresh();
    });
  const paper = previewOf(draft, shop, saved);

  return (
    <div className="grid items-start gap-x-14 gap-y-10 xl:grid-cols-[minmax(0,1fr)_minmax(0,34rem)]">
      <form
        className="min-w-0 space-y-10"
        onSubmit={(event) => {
          event.preventDefault();
          void review();
        }}
      >
        <Section title="Customer">
          <div className="grid gap-4 sm:grid-cols-2">
            <Field id="customer-name" label="Name">
              <Input id="customer-name" value={draft.customerName} onChange={(event) => set("customerName", event.target.value)} maxLength={200} autoComplete="off" placeholder="Ada Lowe" {...wrong("customer-name")} />
            </Field>
            <Field id="customer-email" label="Email (optional)">
              <Input id="customer-email" type="email" value={draft.customerEmail} onChange={(event) => set("customerEmail", event.target.value)} maxLength={200} autoComplete="off" placeholder="ada@example.com" {...wrong("customer-email")} />
            </Field>
          </div>
          <Field id="customer-address" label="Address (optional)">
            <Textarea id="customer-address" value={draft.customerAddress} onChange={(event) => set("customerAddress", event.target.value)} maxLength={300} rows={2} />
          </Field>
        </Section>

        <Section title="What for">
          {products.length > 0 && (
            <datalist id="invoice-products">
              {products.map((product) => (
                <option key={product.name} value={product.name} />
              ))}
            </datalist>
          )}
          <ul className="space-y-3">
            {draft.lines.map((line, index) => (
              <Line
                key={line.key}
                line={line}
                index={index}
                taxes={taxes}
                products={products}
                wrong={wrong}
                onChange={(changes) => setLine(line.key, changes)}
                onRemove={draft.lines.length > 1 ? () => set("lines", draft.lines.filter((each) => each.key !== line.key)) : null}
              />
            ))}
          </ul>
          {draft.lines.length < 100 && (
            <Button
              type="button"
              variant="outline"
              onClick={() => {
                const key = Math.max(...draft.lines.map((line) => line.key)) + 1;
                set("lines", [...draft.lines, blankLine(key)]);
                requestAnimationFrame(() => document.getElementById(`line-${key}-name`)?.focus());
              }}
            >
              <Plus /> Add a line
            </Button>
          )}
        </Section>

        <Section title={quote ? "Dates" : "Payment"}>
          <div className="grid gap-4 sm:grid-cols-2">
            <Field id="due-on" label={quote ? "Open until" : "Due"}>
              <Input id="due-on" type="date" value={draft.dueOn} onChange={(event) => set("dueOn", event.target.value)} {...wrong("due-on")} />
            </Field>
            {quote && (
              <Field id="due-days" label="Days to pay once accepted">
                <Input id="due-days" inputMode="numeric" className="tabular" value={draft.dueDays} onChange={(event) => set("dueDays", event.target.value)} {...wrong("due-days")} />
              </Field>
            )}
          </div>
          <Choice id="ask-deposit" label="Ask for a deposit first" hint="They can still pay everything at once." checked={draft.askDeposit} onChange={(on) => set("askDeposit", on)}>
            {draft.askDeposit && (
              <Field id="deposit" label={`Deposit (${CURRENCY})`}>
                <Input id="deposit" inputMode="decimal" autoComplete="off" className="tabular max-w-40" value={draft.deposit} onChange={(event) => set("deposit", event.target.value)} placeholder="100.00" {...wrong("deposit")} />
              </Field>
            )}
          </Choice>
          <Choice id="part-payments" label="Let them pay in parts" hint="Any amount, as often as they like, until it is paid." checked={draft.partPayments} onChange={(on) => set("partPayments", on)} />
          <Choice
            id="remind"
            label={quote ? "Once accepted, remind them to pay" : "Remind them by email"}
            hint="Three days before it is due, on the day, and 3, 7 and 14 days after. It stops once they pay."
            checked={draft.remind}
            onChange={(on) => set("remind", on)}
          />
        </Section>

        <Section title="Note">
          <Label htmlFor="invoice-note" className="sr-only">
            Note
          </Label>
          <Textarea id="invoice-note" value={draft.note} onChange={(event) => set("note", event.target.value)} maxLength={1000} rows={3} placeholder="Thank you, or how to reach you with a question." />
        </Section>

        {(problem || saveProblem) && (
          <p id="invoice-problem" role="alert" className="text-destructive text-sm font-medium">
            {problem?.message ?? saveProblem}
          </p>
        )}
        <div className="bg-background/85 sticky bottom-0 z-10 -mx-4 flex flex-wrap items-center gap-3 border-t px-4 py-3 backdrop-blur md:static md:mx-0 md:border-0 md:bg-transparent md:p-0">
          <Button type="submit" size="lg" disabled={checking || leaving} className="max-md:flex-1">
            {checking || leaving ? <Loader2 className="animate-spin" /> : <Send />} Send {noun}
          </Button>
          <p role="status" className="text-muted-foreground text-sm">
            {saving ? "Saving" : saved ? "Saved as a draft" : ""}
          </p>
          {id && <Discard id={id} disabled={leaving} onGone={() => leaveFor(`/dashboard/invoices${quote ? "?kind=quote" : ""}`)} />}
        </div>
      </form>

      <section aria-label="Preview" className="bg-accent min-w-0 rounded-[1.75rem] p-3 sm:p-6 xl:sticky xl:top-6">
        <InvoicePaper invoice={paper} heading={false} />
      </section>

      {ready && (
        <SendDialog
          shop={shop.name}
          invoice={ready}
          onClose={() => setReady(null)}
          onSent={(sent) => leaveFor(`/dashboard/invoices/${sent.id}`)}
        />
      )}
    </div>
  );
}

type Outcome = { invoice: Invoice } | { problem: Problem } | { failed: string };
type Stored = { text: string; invoice: Invoice };

const textOf = (draft: Draft) => {
  const checked = toBody(draft);
  return "body" in checked ? JSON.stringify(checked.body) : null;
};

// Keeps the draft at jwallet the same as the one on screen. One save at a time, always ending on the latest text.
function useSavedDraft(draft: Draft, invoice: Invoice | null) {
  const router = useRouter();
  const [last, setLast] = useState<Stored | null>(() => {
    const text = invoice && textOf(draft);
    return text ? { text, invoice } : null;
  });
  const [saving, setSaving] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const latest = useRef(draft);
  const stored = useRef<{ id: string | null; last: Stored | null; attempt: { text: string; key: string } | null; news: boolean }>({ id: invoice?.id ?? null, last, attempt: null, news: false });
  const working = useRef<Promise<Outcome> | null>(null);

  const run = useCallback(async (): Promise<Outcome> => {
    const now = stored.current;
    for (;;) {
      const checked = toBody(latest.current);
      if ("problem" in checked) return checked;
      const text = JSON.stringify(checked.body);
      if (now.last?.text === text) return { invoice: now.last.invoice };
      // The same text after a lost answer is the same draft; other text is another one.
      if (now.attempt?.text !== text) now.attempt = { text, key: crypto.randomUUID() };
      const answer = await saveDraft(now.id, now.attempt.key, now.id ? checked.body : { kind: latest.current.kind, ...checked.body });
      if (!answer?.ok) return { failed: answer?.error ?? "Could not save this." };
      now.id = answer.invoice.id;
      now.last = { text, invoice: answer.invoice };
      now.news = true;
      setLast(now.last);
    }
  }, []);

  const flush = useCallback((): Promise<Outcome> => {
    working.current ??= (async () => {
      setSaving(true);
      setProblem(null);
      try {
        const outcome = await run();
        if ("failed" in outcome) setProblem(outcome.failed);
        return outcome;
      } catch {
        setProblem("Could not save. Check your connection.");
        return { failed: "offline" };
      } finally {
        working.current = null;
        setSaving(false);
      }
    })();
    return working.current;
  }, [run]);

  useEffect(() => {
    latest.current = draft;
    const text = textOf(draft);
    if (!text || text === stored.current.last?.text) return;
    const timer = setTimeout(() => void flush(), PAUSE_MS);
    return () => clearTimeout(timer);
  }, [draft, flush]);

  // Leaving before the pause is over saves the last words too. Then the page gone to is read again, because its list shows this draft.
  useEffect(
    () => () => {
      const now = stored.current;
      void (async () => {
        const text = textOf(latest.current);
        if (text && text !== now.last?.text) await flush();
        if (now.news) router.refresh();
        now.news = false;
      })();
    },
    [flush, router],
  );

  // A reload comes back to this draft. Its own page is for later: with that address, the next time this page is read again the
  // other one would take its place, and with it what is being typed.
  const opened = invoice?.id;
  const id = last?.invoice.id ?? opened;
  useEffect(() => {
    if (!id || id === opened) return;
    const query = new URLSearchParams(window.location.search);
    query.set("draft", id);
    router.replace(`?${query}`, { scroll: false });
  }, [id, opened, router]);

  return { saved: last && textOf(draft) === last.text ? last.invoice : null, saving, problem, flush, id };
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="space-y-5 border-t pt-7">
      <h2 className="text-[1.15rem] font-semibold tracking-tight">{title}</h2>
      {children}
    </section>
  );
}

function Field({ id, label, children, className }: { id: string; label: string; children: React.ReactNode; className?: string }) {
  return (
    <div className={cn("grid content-start gap-2", className)}>
      <Label htmlFor={id}>{label}</Label>
      {children}
    </div>
  );
}

function Choice({ id, label, hint, checked, onChange, children }: { id: string; label: string; hint: string; checked: boolean; onChange: (on: boolean) => void; children?: React.ReactNode }) {
  return (
    <div className="space-y-3 border-t pt-5">
      <div className="flex items-start justify-between gap-4">
        <div>
          <Label htmlFor={id}>{label}</Label>
          <p id={`${id}-hint`} className="text-muted-foreground mt-1 text-sm">
            {hint}
          </p>
        </div>
        <Switch id={id} checked={checked} onCheckedChange={onChange} aria-describedby={`${id}-hint`} />
      </div>
      {children}
    </div>
  );
}

function Line({
  line,
  index,
  taxes,
  products,
  wrong,
  onChange,
  onRemove,
}: {
  line: DraftLine;
  index: number;
  taxes: TaxChoice[];
  products: Offered[];
  wrong: (field: string) => object;
  onChange: (changes: Partial<DraftLine>) => void;
  onRemove: (() => void) | null;
}) {
  const id = (field: string) => `line-${line.key}-${field}`;
  const amount = lineAmount(parseMoney(line.price, CURRENCY)?.amountMinor ?? "0", line.quantity) ?? "0";
  const label = "text-muted-foreground text-xs font-normal";
  return (
    <li className="bg-accent grid grid-cols-2 gap-3 rounded-[1.25rem] p-4 sm:grid-cols-[6rem_9rem_minmax(0,1fr)]" aria-label={`Line ${index + 1}`}>
      <div className="col-span-2 grid gap-1.5 sm:col-span-3">
        <Label htmlFor={id("name")} className={label}>
          Description
        </Label>
        <Input id={id("name")} value={line.name} list="invoice-products" onChange={(event) => onChange(named(line, event.target.value, products))} maxLength={200} autoComplete="off" placeholder="Office plants, monthly care" {...wrong(id("name"))} />
      </div>
      <div className="grid gap-1.5">
        <Label htmlFor={id("quantity")} className={label}>
          Quantity
        </Label>
        <Input id={id("quantity")} value={line.quantity} onChange={(event) => onChange({ quantity: event.target.value })} inputMode="decimal" autoComplete="off" className="tabular" {...wrong(id("quantity"))} />
      </div>
      <div className="grid gap-1.5">
        <Label htmlFor={id("price")} className={label}>
          Price each
        </Label>
        <Input id={id("price")} value={line.price} onChange={(event) => onChange({ price: event.target.value })} inputMode="decimal" autoComplete="off" placeholder="0.00" className="tabular" {...wrong(id("price"))} />
      </div>
      <p className="tabular col-span-2 flex items-baseline justify-between gap-4 self-end font-semibold sm:col-span-1 sm:justify-end sm:pb-2.5 sm:text-sm">
        <span className="text-muted-foreground text-sm font-normal sm:sr-only">Amount</span>
        {formatMoney({ amountMinor: amount, currency: CURRENCY })}
      </p>
      <div className="col-span-2 flex items-center justify-between gap-3 empty:hidden sm:col-span-3">
        {taxes.length > 0 && (
          <label className="text-muted-foreground flex min-w-0 items-center gap-2 text-xs">
            Tax
            <select
              value={line.taxRate}
              onChange={(event) => onChange({ taxRate: event.target.value })}
              className="bg-card text-foreground focus-visible:ring-ring/50 select-chevron h-8 min-w-0 appearance-none rounded-lg border pr-8 pl-2.5 text-xs text-ellipsis outline-none focus-visible:ring-[3px]"
            >
              {taxes.map((tax) => (
                <option key={tax.id} value={tax.id}>
                  {tax.label}
                </option>
              ))}
            </select>
          </label>
        )}
        {onRemove && (
          <Button type="button" variant="ghost" size="sm" className="-mr-2 ml-auto" onClick={onRemove} aria-label={`Remove line ${index + 1}`}>
            <Trash /> Remove
          </Button>
        )}
      </div>
    </li>
  );
}

function Discard({ id, disabled, onGone }: { id: string; disabled: boolean; onGone: () => void }) {
  const [problem, setProblem] = useState<string | null>(null);
  const [pending, start] = useTransition();
  const discard = () =>
    start(async () => {
      const form = new FormData();
      form.set("id", id);
      const answer = await sendForm(discardDraft, null, form);
      if (!answer?.ok) return setProblem(answer?.error ?? "Something went wrong.");
      toast.success("Draft deleted");
      onGone();
    });
  return (
    <span className="ml-auto flex items-center gap-2">
      {problem && (
        <span role="alert" className="text-destructive text-xs">
          {problem}
        </span>
      )}
      <Button type="button" variant="ghost" disabled={pending || disabled} onClick={discard}>
        Delete draft
      </Button>
    </span>
  );
}

function SendDialog({ invoice, shop, onClose, onSent }: { invoice: Invoice; shop: string; onClose: () => void; onSent: (sent: Invoice) => void }) {
  const [state, setState] = useState<ActionResult<{ invoice: Invoice }>>(null);
  const [sending, setSending] = useState<"email" | "link" | null>(null);
  const total = formatMoney({ amountMinor: String(invoice.total), currency: CURRENCY });
  const send = async (how: "email" | "link") => {
    setSending(how);
    const form = new FormData();
    form.set("id", invoice.id);
    form.set("email", String(how === "email"));
    const answer = await sendForm(sendInvoice, null, form);
    setSending(null);
    setState(answer);
    if (!answer?.ok) return;
    toast.success(how === "email" ? `${answer.invoice.number} is on its way to ${invoice.customer_email}` : `${answer.invoice.number} is ready to share`);
    if (how === "email") post({ slip: total, shop });
    onClose();
    onSent(answer.invoice);
  };
  return (
    <Dialog open onOpenChange={(open) => !open && !sending && onClose()}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>
            Send {invoice.kind === "quote" ? "a quote" : "an invoice"} for {total}?
          </DialogTitle>
          <DialogDescription>
            To {invoice.customer_name}. It gets its number now, and what it says can no longer be changed{invoice.kind === "invoice" ? ", only the due date" : ""}.
          </DialogDescription>
        </DialogHeader>
        <FormError state={state} />
        <DialogFooter className="sm:flex-col sm:gap-2">
          {invoice.customer_email && (
            <Button size="lg" disabled={sending !== null} onClick={() => void send("email")}>
              {sending === "email" && <Loader2 className="animate-spin" />} Email it to {invoice.customer_email}
            </Button>
          )}
          <Button size="lg" variant={invoice.customer_email ? "outline" : "default"} disabled={sending !== null} onClick={() => void send("link")}>
            {sending === "link" && <Loader2 className="animate-spin" />} {invoice.customer_email ? "I will share the link myself" : "Get a link to share"}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
