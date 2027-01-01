import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight, Plus, Search } from "@/components/icons";
import { InvoiceSettingsDialog } from "@/components/invoices/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { FILTER } from "@/components/merchant/filter";
import { Records } from "@/components/merchant/Records";
import { Headline, Tally } from "@/components/merchant/Stage";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { cn } from "@/lib/utils";
import { merchantApi, type List } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { dateLine, INVOICE_TABS, invoiceStatus, rowNote, type Invoice, type InvoiceSummary } from "@/lib/merchant/invoices";
import { invoiceSettings } from "@/lib/merchant/invoicing";

export const metadata: Metadata = { title: "Invoices" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;
type View = { kind: "invoice" | "quote"; status: string; q: string; after: string };

export default function InvoicesPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <PageHeader
        title="Invoices"
        description="Bill a customer by name and be paid online. We send the reminders."
        actions={
          <Can permission="payments.manage">
            <Suspense fallback={null}>
              <Defaults />
            </Suspense>
            <Button asChild variant="outline">
              <Link href="/dashboard/invoices/new?kind=quote">New quote</Link>
            </Button>
            <Button asChild>
              <Link href="/dashboard/invoices/new">
                <Plus /> New invoice
              </Link>
            </Button>
          </Can>
        }
      />
      <SwitchedOff feature="invoices" />
      <Suspense fallback={<Loading />}>
        <WithMerchant>{() => Content({ searchParams })}</WithMerchant>
      </Suspense>
    </>
  );
}

const Defaults = async () => <InvoiceSettingsDialog settings={await invoiceSettings()} />;

function address(view: Partial<View>) {
  const query = new URLSearchParams();
  if (view.kind === "quote") query.set("kind", "quote");
  if (view.status && view.status !== "all") query.set("status", view.status);
  if (view.q) query.set("q", view.q);
  if (view.after) query.set("after", view.after);
  return `/dashboard/invoices${query.size ? `?${query}` : ""}`;
}

async function Content({ searchParams }: { searchParams: SearchParams }) {
  const given = await searchParams;
  const one = (name: string) => (typeof given[name] === "string" ? given[name] : "");
  const kind = one("kind") === "quote" ? "quote" : "invoice";
  const status = INVOICE_TABS[kind].find(([id]) => id === one("status"))?.[0] ?? "all";
  const view: View = { kind, status, q: one("q").slice(0, 100), after: one("after") };
  const query = new URLSearchParams({ kind, status, limit: "50", ...(view.q ? { search: view.q } : {}), ...(view.after ? { starting_after: view.after } : {}) });
  const [summary, page] = await Promise.all([merchantApi<InvoiceSummary>("/invoicing/summary"), merchantApi<List<Invoice>>(`/v1/invoices?${query}`)]);
  const narrowed = status !== "all" || Boolean(view.q) || Boolean(view.after);
  return (
    <>
      {(summary.unpaid.count > 0 || summary.collected.count > 0) && <Owed summary={summary} />}
      <section aria-label={kind === "quote" ? "Quotes" : "Invoices"} className="rise-in space-y-4" style={{ "--i": 1 } as React.CSSProperties}>
        <div className="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
          <nav aria-label="Show" className="flex w-fit gap-1">
            {(["invoice", "quote"] as const).map((each) => (
              <Link key={each} href={address({ kind: each })} aria-current={each === kind ? "page" : undefined} className={cn(FILTER, "h-10 text-base")}>
                {each === "quote" ? "Quotes" : "Invoices"}
              </Link>
            ))}
          </nav>
          <form action="/dashboard/invoices" role="search" className="relative lg:w-80">
            {kind === "quote" && <input type="hidden" name="kind" value="quote" />}
            {status !== "all" && <input type="hidden" name="status" value={status} />}
            <Search className="text-muted-foreground pointer-events-none absolute top-1/2 left-4 size-4.5 -translate-y-1/2" aria-hidden />
            <Input key={view.q} type="search" name="q" defaultValue={view.q} placeholder="Customer or number" aria-label={`Search ${kind}s`} className="h-11 pr-4 pl-11" />
          </form>
        </div>
        <nav aria-label="Status" className="-mx-4 flex gap-1 overflow-x-auto px-4 py-1 [scrollbar-width:none] md:mx-0 md:px-0">
          {INVOICE_TABS[kind].map(([id, label]) => (
            <Link
              key={id}
              href={address({ kind, status: id, q: view.q })}
              aria-current={id === status ? "page" : undefined}
              className={FILTER}
            >
              {label}
            </Link>
          ))}
        </nav>
        {page.data.length === 0 ? (
          <Empty kind={kind} narrowed={narrowed} />
        ) : (
          <div>
            <Records
              what="Customer"
              whenLabel={kind === "quote" ? "Open" : "Due"}
              rows={page.data.map((invoice) => {
                const { label, tone } = invoiceStatus(invoice.status);
                const date = invoice.status === "paid" || invoice.status === "cancelled" ? "" : dateLine(invoice);
                return {
                  id: invoice.id,
                  href: `/dashboard/invoices/${invoice.id}`,
                  name: invoice.customer_name,
                  note: [invoice.number, rowNote(invoice)].filter(Boolean).join(", ") || undefined,
                  phoneNote: [invoice.number, date].filter(Boolean).join(", ") || "Not sent yet",
                  status: <StatusBadge status={tone} label={label} />,
                  when: date,
                  amount: restMoney(invoice.total, invoice.currency),
                };
              })}
            />
            {(page.has_more || view.after) && (
              <div className="flex justify-between border-t pt-3">
                {view.after ? (
                  <Button asChild variant="ghost">
                    <Link href={address({ ...view, after: "" })}>Newest</Link>
                  </Button>
                ) : (
                  <span />
                )}
                {page.has_more && (
                  <Button asChild variant="ghost">
                    <Link href={address({ ...view, after: page.data[page.data.length - 1].id })}>
                      Older <ArrowRight />
                    </Link>
                  </Button>
                )}
              </div>
            )}
          </div>
        )}
      </section>
    </>
  );
}

// What is still to come in, and how much of it is late.
function Owed({ summary: { unpaid, overdue, collected } }: { summary: InvoiceSummary }) {
  const late = unpaid.amount > 0 ? (overdue.amount / unpaid.amount) * 100 : 0;
  const many = (count: number) => `${count} invoice${count === 1 ? "" : "s"}`;
  return (
    <Tally aria-label="What you are owed">
      <Headline
        label="You are owed"
        value={restMoney(unpaid.amount, unpaid.currency)}
        note={overdue.count === 0 && (unpaid.count > 0 ? `${many(unpaid.count)}, none of them late.` : "Every invoice is paid.")}
      />
      <dl className="grid gap-5">
        {overdue.count > 0 && (
          <div>
            <div className="flex items-baseline justify-between gap-4">
              <dt>
                <Link href={address({ status: "overdue" })} className="focus-visible:ring-ring/60 text-destructive rounded font-semibold underline underline-offset-4 outline-none focus-visible:ring-[3px]">
                  Overdue, on {many(overdue.count)}
                </Link>
              </dt>
              <dd className="tabular font-semibold">{restMoney(overdue.amount, overdue.currency)}</dd>
            </div>
            <div className="bg-foreground/10 mt-3 h-1.5 overflow-hidden rounded-full" aria-hidden>
              <div className="bg-destructive bar-grow h-full rounded-full" style={{ width: `${late}%` }} />
            </div>
          </div>
        )}
        <div className={cn("flex items-baseline justify-between gap-4", overdue.count > 0 && "border-t pt-5")}>
          <dt className="text-muted-foreground">
            Came in, last 30 days
            <span className="block text-sm">
              {collected.count} payment{collected.count === 1 ? "" : "s"}, before fees and refunds
            </span>
          </dt>
          <dd className="tabular font-semibold">{restMoney(collected.amount, collected.currency)}</dd>
        </div>
      </dl>
    </Tally>
  );
}

function Empty({ kind, narrowed }: { kind: View["kind"]; narrowed: boolean }) {
  return (
    <div className="flex flex-col items-center px-6 py-14 text-center">
      <ArtIcon name="envelope" className="mb-5 size-40" />
      <h2 className="font-display text-[2.1rem] leading-[1.06]">{narrowed ? `No ${kind}s here` : kind === "quote" ? "Agree the price first" : "Send your first invoice"}</h2>
      <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
        {narrowed
          ? "Try another tab, or other words."
          : kind === "quote"
            ? "Send a quote. When the customer accepts it, it turns into an invoice they can pay."
            : "Say who it is for and what they owe. They pay by card or from their balance, all at once or in parts."}
      </p>
      {narrowed && (
        <Button asChild variant="outline" className="mt-5">
          <Link href={address({ kind })}>Show all {kind}s</Link>
        </Button>
      )}
    </div>
  );
}

function Loading() {
  return (
    <div className="space-y-8" aria-busy="true" aria-label="Loading invoices">
      <Skeleton className="h-44 rounded-[1.75rem]" />
      <Skeleton className="h-96 rounded-[1.75rem]" />
    </div>
  );
}
