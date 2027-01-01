"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { AlertCircle, ArrowRight, Loader2 } from "@/components/icons";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { OPEN_INVOICE_ORDER_MUTATION, type CustomerInvoice, type OpenInvoiceOrderData, type OpenInvoiceOrderVariables } from "@/graphql/invoices";
import { graphql } from "@/lib/graphql";
import { dayText, documentTitle } from "@/lib/invoices/document";
import { partProblem, payChoices, type PayChoice } from "@/lib/invoices/pay";
import { formatMoney, parseMoney } from "@/lib/money";
import { cn } from "@/lib/utils";
import { Checkout } from "../../checkout/[orderId]/Checkout";
import { Panel } from "./Panel";

// How much to pay now, then the same checkout as everywhere else in place of the choice.
export function PayInvoice({ invoice }: { invoice: CustomerInvoice }) {
  const router = useRouter();
  const [orderId, setOrderId] = useState(invoice.payingOrderId);
  const choices = payChoices(invoice);
  const [chosen, setChosen] = useState<PayChoice["id"]>(choices[0].id);
  const [typed, setTyped] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const { currency } = invoice.total;

  if (orderId) {
    return (
      <div className="bg-card space-y-2 rounded-[1.75rem] p-5">
        <Checkout orderId={orderId} email={invoice.customerEmail ?? undefined} />
        <Button
          variant="ghost"
          className="w-full"
          onClick={() => {
            setOrderId(null);
            router.refresh();
          }}
        >
          Back to the invoice
        </Button>
      </div>
    );
  }

  const choice = choices.find((each) => each.id === chosen) ?? choices[0];
  const amount = choice.amount ?? parseMoney(typed, currency);
  const pay = async (event: React.FormEvent) => {
    event.preventDefault();
    const wrong = choice.id === "part" ? partProblem(invoice, typed) : null;
    if (wrong || !amount) return setProblem(wrong);
    setBusy(true);
    setProblem(null);
    try {
      const { openInvoiceOrder } = await graphql<OpenInvoiceOrderData, OpenInvoiceOrderVariables>(OPEN_INVOICE_ORDER_MUTATION, {
        input: { code: invoice.code, amountMinor: amount.amountMinor },
      });
      if (openInvoiceOrder.order) setOrderId(openInvoiceOrder.order.id);
      else {
        setProblem(openInvoiceOrder.errors[0]?.message ?? "Something went wrong. You were not charged.");
        router.refresh(); // it may have been paid or cancelled meanwhile
      }
    } catch (error) {
      setProblem(error instanceof Error ? error.message : "Something went wrong. You were not charged.");
    } finally {
      setBusy(false);
    }
  };

  const late = invoice.status === "OVERDUE";
  const some = BigInt(invoice.paid.amountMinor) > BigInt(0);
  return (
    <Panel
      title={documentTitle(invoice)}
      late={late}
      headline={formatMoney(invoice.dueNow)}
      lead={
        <>
          {late ? "Was due" : "Due"} {dayText(invoice.dueOn)}
          {some && `. ${formatMoney(invoice.paid)} of ${formatMoney(invoice.total)} is paid`}
          {!some && invoice.dueNow.amountMinor !== invoice.total.amountMinor && `. A deposit, from a total of ${formatMoney(invoice.total)}`}
        </>
      }
    >
      {invoice.payable ? (
        <form onSubmit={pay} className="space-y-5">
          {choices.length > 1 && (
            <fieldset disabled={busy}>
              <legend className="mb-3 font-semibold">Pay now</legend>
              <RadioGroup
                value={choice.id}
                onValueChange={(id) => {
                  setChosen(id as PayChoice["id"]);
                  setProblem(null);
                }}
                className="gap-2.5"
              >
                {choices.map((each) => (
                  <Label
                    key={each.id}
                    htmlFor={`pay-${each.id}`}
                    className={cn(
                      "bg-card border-input flex min-h-15 cursor-pointer items-center gap-3 rounded-[0.875rem] border px-4 py-3 text-base font-normal transition-shadow",
                      each.id === choice.id && "border-primary shadow-[inset_0_0_0_1px_var(--primary)]",
                    )}
                  >
                    <RadioGroupItem id={`pay-${each.id}`} value={each.id} />
                    <span className="flex-1 font-semibold">{each.label}</span>
                    {each.amount && <span className="tabular">{formatMoney(each.amount)}</span>}
                  </Label>
                ))}
              </RadioGroup>
            </fieldset>
          )}
          {choice.id === "part" && (
            <div className="space-y-2">
              <Label htmlFor="part-amount">Amount ({currency})</Label>
              <Input
                id="part-amount"
                inputMode="decimal"
                autoComplete="off"
                autoFocus
                value={typed}
                disabled={busy}
                onChange={(event) => {
                  setTyped(event.target.value);
                  setProblem(null);
                }}
                placeholder="50.00"
                className="tabular bg-card h-13 text-lg"
                aria-describedby="part-hint"
                aria-invalid={problem ? true : undefined}
              />
              <p id="part-hint" className="text-muted-foreground text-sm">
                Pay the rest whenever you like before it is due.
              </p>
            </div>
          )}
          {problem && (
            <Alert variant="destructive">
              <AlertCircle />
              <AlertDescription>{problem}</AlertDescription>
            </Alert>
          )}
          <Button type="submit" size="xl" className="cursor-card w-full" disabled={busy} aria-busy={busy}>
            {busy ? <Loader2 className="animate-spin" /> : <>{amount ? `Pay ${formatMoney(amount)}` : "Continue"} <ArrowRight /></>}
          </Button>
          <p className="text-pretty">By card, or from a jwallet balance. No account needed.</p>
        </form>
      ) : (
        <p className="text-pretty">{invoice.merchantName} cannot take payments online at the moment. Try again later, or ask them how to pay.</p>
      )}
    </Panel>
  );
}
