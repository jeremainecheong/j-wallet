import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { InvoiceEditor } from "@/components/invoices/InvoiceEditor";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi } from "@/lib/merchant/api";
import { draftOf, newDraft } from "@/lib/merchant/invoiceDraft";
import type { Invoice } from "@/lib/merchant/invoices";
import { invoiceSettings, invoicingShop, offered } from "@/lib/merchant/invoicing";

export const metadata: Metadata = { title: "New invoice" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

// ?kind=quote for a quote, ?from=<id> to start from a copy of another one.
export default function NewInvoicePage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/invoices">
          <ChevronLeft /> Invoices
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-[40rem] rounded-3xl" />}>
        <WithMerchant>{() => Editor({ searchParams })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Editor({ searchParams }: { searchParams: SearchParams }) {
  const { kind, from } = await searchParams;
  const [settings, { shop, taxes, today }, products, old] = await Promise.all([invoiceSettings(), invoicingShop(), offered(), typeof from === "string" ? copied(from) : null]);
  const initial = old ? draftOf(old, { settings, today }) : newDraft(kind === "quote" ? "quote" : "invoice", settings, today);
  return (
    <>
      <PageHeader title={initial.kind === "quote" ? "New quote" : "New invoice"} description={old ? `A copy of ${old.number ?? "your draft"}. Change what is different.` : undefined} />
      <InvoiceEditor key={`${initial.kind}:${old?.id ?? ""}`} initial={initial} invoice={null} shop={shop} taxes={taxes} products={products} />
    </>
  );
}

const copied = (id: string) =>
  merchantApi<Invoice>(`/v1/invoices/${encodeURIComponent(id)}`).catch((error: unknown) => {
    if (error instanceof MerchantApiError && error.status === 404) return null;
    throw error;
  });
