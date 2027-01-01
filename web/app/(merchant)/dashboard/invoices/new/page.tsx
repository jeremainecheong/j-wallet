import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { InvoiceEditor } from "@/components/invoices/InvoiceEditor";
import { WithMerchant } from "@/components/merchant/guard";
import { BackTo } from "@/components/shell/BackTo";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi } from "@/lib/merchant/api";
import { draftOf, newDraft } from "@/lib/merchant/invoiceDraft";
import type { Invoice } from "@/lib/merchant/invoices";
import { invoiceSettings, invoicingShop, offered } from "@/lib/merchant/invoicing";

export const metadata: Metadata = { title: "New invoice" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// ?kind=quote for a quote, ?from=<id> to start from a copy of another one. The editor adds ?draft=<id> once it has saved something.
export default function NewInvoicePage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <BackTo href="/dashboard/invoices">Invoices</BackTo>
      <Soon fallback={<Skeleton className="h-[40rem] rounded-3xl" />}>
        <WithMerchant>{() => Editor({ searchParams })}</WithMerchant>
      </Soon>
    </>
  );
}

async function Editor({ searchParams }: { searchParams: SearchParams }) {
  const { kind, from, draft } = await searchParams;
  const [settings, { shop, taxes, today }, products, old, started] = await Promise.all([invoiceSettings(), invoicingShop(), offered(), find(from), find(draft)]);
  if (started && started.status !== "draft") redirect(`/dashboard/invoices/${started.id}`);
  const initial = started ? draftOf(started) : old ? draftOf(old, { settings, today }) : newDraft(kind === "quote" ? "quote" : "invoice", settings, today);
  return (
    <>
      <PageHeader title={initial.kind === "quote" ? "New quote" : "New invoice"} description={old ? `A copy of ${old.number ?? "your draft"}. Change what is different.` : undefined} />
      {/* The draft is not in the key: it gets its id while somebody is typing. */}
      <InvoiceEditor key={`${initial.kind}:${from}`} initial={initial} invoice={started} shop={shop} taxes={taxes} products={products} />
    </>
  );
}

async function find(id: string | string[] | undefined): Promise<Invoice | null> {
  if (typeof id !== "string") return null;
  try {
    return await merchantApi<Invoice>(`/v1/invoices/${encodeURIComponent(id)}`);
  } catch (error) {
    if (error instanceof MerchantApiError && error.status === 404) return null;
    throw error;
  }
}
