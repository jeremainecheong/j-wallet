import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft, Copy, Download } from "@/components/icons";
import { CancelDialog, RecordPaymentDialog, RemindButton, RemovePaymentButton, RescheduleDialog } from "@/components/invoices/forms";
import { InvoiceEditor } from "@/components/invoices/InvoiceEditor";
import { InvoicePaper } from "@/components/invoices/InvoicePaper";
import { PrintOnArrival } from "@/components/invoices/PrintOnArrival";
import { CopyButton } from "@/components/merchant/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { Headline, Tally } from "@/components/merchant/Stage";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { dayText, methodText } from "@/lib/invoices/document";
import { MerchantApiError, merchantApi } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { draftOf } from "@/lib/merchant/invoiceDraft";
import { dateLine, invoiceStatus, isOver, shopDocument, type Invoice } from "@/lib/merchant/invoices";
import { invoicingShop, offered } from "@/lib/merchant/invoicing";
import { siteOrigin } from "@/lib/origin";

export const metadata: Metadata = { title: "Invoice" };

type Params = Promise<{ id: string }>;

export default function InvoicePage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit print:hidden">
        <Link href="/dashboard/invoices">
          <ChevronLeft /> Invoices
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-[40rem] rounded-[1.75rem]" />}>
        <WithMerchant>{() => Detail({ params })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Detail({ params }: { params: Params }) {
  const { id } = await params;
  let invoice: Invoice;
  try {
    invoice = await merchantApi<Invoice>(`/v1/invoices/${encodeURIComponent(id)}`);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>
            <h1>Invoice not found</h1>
          </CardTitle>
          <CardDescription>It may belong to another business, or be a draft that was deleted.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const [{ shop, taxes, today }, origin] = await Promise.all([invoicingShop(), siteOrigin()]);
  if (invoice.status === "draft") {
    return (
      <>
        <PageHeader title={invoice.kind === "quote" ? "Draft quote" : "Draft invoice"} description="Nobody sees it until you send it." />
        <InvoiceEditor key={invoice.id} initial={draftOf(invoice)} invoice={invoice} shop={shop} taxes={taxes} products={await offered()} />
      </>
    );
  }
  const paper = shopDocument(invoice, shop, origin);
  const { label, tone } = invoiceStatus(invoice.status);
  const over = isOver(invoice);
  const live = !over && invoice.kind === "invoice";
  // A quote that ran out can be opened again.
  const movable = !over || invoice.status === "expired";
  return (
    <>
      <PrintOnArrival />
      {!over && <KeepFresh />}
      <div className="flex flex-wrap items-end justify-between gap-4 print:hidden">
        <div className="min-w-0 space-y-2">
          <h1 className="font-display text-3xl leading-[0.98] break-words md:text-[2.25rem]">{invoice.customer_name}</h1>
          <p className="text-muted-foreground flex flex-wrap items-center gap-x-3 gap-y-1 text-[0.95rem]">
            <span className="tabular text-foreground font-medium">{invoice.number}</span>
            <StatusBadge status={tone} label={label} />
            {!over && <span>{dateLine(invoice)}</span>}
          </p>
        </div>
        <Can permission="payments.manage">
          <div className="flex flex-wrap items-center gap-2">
            {live && invoice.status !== "paying" && <RecordPaymentDialog invoice={invoice} today={today} />}
            {movable && <RescheduleDialog invoice={invoice} today={today} />}
            <Button asChild variant="outline">
              <Link href={`/dashboard/invoices/new?from=${invoice.id}`}>
                <Copy /> Copy to new
              </Link>
            </Button>
          </div>
        </Can>
      </div>
      <div className="grid grid-cols-1 items-start gap-x-14 gap-y-10 lg:grid-cols-[minmax(0,1fr)_21rem] print:block">
        <div className="min-w-0 space-y-10">
          <Money invoice={invoice} />
          {invoice.payments.length > 0 && <Payments invoice={invoice} />}
          <div className="bg-accent rounded-[1.75rem] p-3 sm:p-8 print:bg-transparent print:p-0">
            <InvoicePaper invoice={paper} heading={false} className="print:rounded-none print:p-0 print:shadow-none print:ring-0" />
          </div>
        </div>
        <aside aria-label="Send, remind and change" className="space-y-10 print:hidden">
          <section aria-label="Send it" className="space-y-4">
            <h2 className="text-[1.15rem] font-semibold tracking-tight">{over ? "Your copy" : "The customer's page"}</h2>
            {!over && paper.url && (
              <div className="bg-accent flex items-center gap-2 rounded-[0.875rem] py-1.5 pr-1.5 pl-3.5">
                <code className="min-w-0 flex-1 truncate font-mono text-xs">{paper.url.replace(/^https?:\/\//, "")}</code>
                <CopyButton value={paper.url} label="Copy link" />
              </div>
            )}
            <Button asChild variant="outline" className="w-full">
              <a href={`/dashboard/invoices/${invoice.id}/pdf`} target="_blank" rel="noopener">
                <Download /> Download PDF
              </a>
            </Button>
            {!over && invoice.customer_email && (
              <Can permission="payments.manage">
                <RemindButton invoice={invoice} />
              </Can>
            )}
          </section>
          <History invoice={invoice} />
          {movable && invoice.status !== "paying" && (
            <Can permission="payments.manage">
              <CancelDialog invoice={invoice} />
            </Can>
          )}
        </aside>
      </div>
    </>
  );
}

function Money({ invoice }: { invoice: Invoice }) {
  const money = (amount: number) => restMoney(amount, invoice.currency);
  const quote = invoice.kind === "quote";
  const headline = quote ? ["Quoted", invoice.total] : invoice.status === "paid" ? ["Paid", invoice.amount_paid] : invoice.status === "cancelled" ? ["Billed, then cancelled", invoice.total] : ["Left to pay", invoice.amount_remaining];
  return (
    <Tally aria-label="Money" className="md:grid-cols-1 print:hidden">
      <div>
        <Headline
          label={headline[0]}
          value={money(Number(headline[1]))}
          note={
            quote ? (
              <QuoteLine invoice={invoice} />
            ) : (
              <>
                {invoice.status === "paid" ? "All of it is in" : `${money(invoice.amount_paid)} of ${money(invoice.total)} is paid`}
                {invoice.amount_refunded > 0 && `, ${money(invoice.amount_refunded)} was refunded`}
                {invoice.deposit && invoice.amount_paid < invoice.deposit && !isOver(invoice) ? `. You asked for ${money(invoice.deposit)} first` : ""}.
              </>
            )
          }
        />
        {!quote && invoice.status !== "paid" && (
          <div className="bg-muted mt-6 h-2 max-w-xl overflow-hidden rounded-full" aria-hidden>
            <div className="bar-grow bg-primary h-full rounded-full" style={{ width: `${(invoice.amount_paid / invoice.total) * 100}%` }} />
          </div>
        )}
        {invoice.quote && (
          <Link href={`/dashboard/invoices/${invoice.quote}`} className="mt-4 inline-block text-sm font-medium underline underline-offset-4">
            See the quote it came from
          </Link>
        )}
      </div>
    </Tally>
  );
}

function QuoteLine({ invoice }: { invoice: Invoice }) {
  if (invoice.status === "accepted" && invoice.invoice) {
    return (
      <>
        {invoice.answered_by ? `Accepted by ${invoice.answered_by}. ` : "Accepted. "}
        <Link href={`/dashboard/invoices/${invoice.invoice}`} className="text-foreground font-medium underline underline-offset-4">
          See the invoice
        </Link>
      </>
    );
  }
  if (invoice.status === "declined") return <>The customer said no this time.</>;
  if (invoice.status === "expired") return <>It closed without an answer. Change the date to open it again.</>;
  if (invoice.status === "cancelled") return <>You took it back.</>;
  return <>Waiting for an answer. Once accepted it becomes an invoice, due {invoice.due_days === 0 ? "the same day" : `${invoice.due_days} days later`}.</>;
}

function Payments({ invoice }: { invoice: Invoice }) {
  return (
    <section aria-label="Payments" className="print:hidden">
      <h2 className="mb-4 text-[1.15rem] font-semibold tracking-tight">Payments</h2>
      <ul className="divide-y border-y">
        {invoice.payments.map((payment) => (
          <li key={payment.id} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 py-3.5">
            <div className="min-w-0">
              <p className="font-medium">{dayText(payment.paid_at.slice(0, 10), "short")}</p>
              <p className="text-muted-foreground text-sm">
                {payment.order ? `Online, ${methodText(payment.method)}` : `${methodText(payment.method).replace(/^./, (first) => first.toUpperCase())}, recorded by you`}
                {payment.amount_refunded > 0 && `. ${restMoney(payment.amount_refunded, invoice.currency)} refunded`}
              </p>
            </div>
            <div className="flex items-center gap-2">
              <span className="tabular font-semibold">{restMoney(payment.amount, invoice.currency)}</span>
              {payment.order ? (
                <Button asChild variant="ghost" size="sm">
                  <Link href={`/dashboard/orders/${payment.order}`}>View or refund</Link>
                </Button>
              ) : (
                invoice.status !== "cancelled" && (
                  <Can permission="payments.manage">
                    <RemovePaymentButton invoiceId={invoice.id} paymentId={payment.id} />
                  </Can>
                )
              )}
            </div>
          </li>
        ))}
      </ul>
    </section>
  );
}

// What happened to it, newest last, and what comes next.
function History({ invoice }: { invoice: Invoice }) {
  const quote = invoice.kind === "quote";
  const steps: [string, number | null][] = [
    ["Sent", invoice.sent_at],
    ["First opened by the customer", invoice.viewed_at],
    [invoice.reminders > 1 ? `Reminded, ${invoice.reminders} times so far` : "Reminded", invoice.reminded_at],
    [invoice.status === "declined" ? "Declined" : `Accepted${invoice.answered_by ? ` by ${invoice.answered_by}` : ""}`, invoice.answered_at],
    ["Paid in full", invoice.paid_at],
    ["Cancelled", invoice.cancelled_at],
  ];
  const past = steps.filter((step): step is [string, number] => step[1] !== null).sort((a, b) => a[1] - b[1]);
  const why = !invoice.customer_email ? "No email address, so no reminders." : !invoice.remind ? "Reminders are off." : null;
  return (
    <section aria-label="History" className="border-t pt-7">
      <h2 className="text-[1.15rem] font-semibold tracking-tight">History</h2>
      <ol className="mt-5 space-y-5 text-sm">
        {past.map(([what, at]) => (
          <li key={what} className="border-primary border-l-2 pl-3">
            <p className="font-medium">{what}</p>
            <Time at={at} className="text-muted-foreground" />
          </li>
        ))}
        {!isOver(invoice) && !quote && (
          <li className="border-l-2 border-dashed pl-3">
            {invoice.next_reminder_at ? (
              <>
                <p className="font-medium">Next reminder</p>
                <Time at={invoice.next_reminder_at} className="text-muted-foreground" />
              </>
            ) : (
              <p className="text-muted-foreground">{why ?? "No more reminders are planned."}</p>
            )}
          </li>
        )}
        {quote && past.length === 1 && <li className="text-muted-foreground pl-3.5">They have not opened it yet.</li>}
      </ol>
    </section>
  );
}
