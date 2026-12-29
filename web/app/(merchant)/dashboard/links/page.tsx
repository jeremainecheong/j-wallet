import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { NewLinkDialog } from "@/components/links/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { merchantApi, type List, type PaymentLink } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { collectedByLinks, LINK_STATE_LABEL, linkState, priceText, salesText } from "@/lib/merchant/paymentLinks";

export const metadata: Metadata = { title: "Payment links" };

export default function PaymentLinksPage() {
  return (
    <>
      <PageHeader
        title="Payment links"
        description="Sell without a website. Send a link or print its QR code, and people pay from their phone."
        actions={
          <Can permission="payments.manage">
            <NewLinkDialog />
          </Can>
        }
      />
      <Suspense fallback={<LinksSkeleton />}>
        <WithMerchant>{() => Links()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Links() {
  const { data: links, has_more: more } = await merchantApi<List<PaymentLink>>("/v1/payment_links?limit=100");
  if (links.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="coin" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Put something on sale</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          A class, a cake, a tip jar. Name it, set a price, and send the link or print its code. Buyers need no app and no account.
        </p>
      </div>
    );
  }
  return (
    <>
      <Collected links={links} more={more} />
      <div className="surface rise-in overflow-hidden" style={{ "--i": 1 } as React.CSSProperties}>
        <Table>
          <TableHeader className="max-md:sr-only">
            <TableRow>
              <TableHead className="pl-6">For sale</TableHead>
              <TableHead>Status</TableHead>
              <TableHead className="max-md:hidden">Sales</TableHead>
              <TableHead className="max-md:hidden">Left</TableHead>
              <TableHead className="text-right">Collected</TableHead>
              <TableHead className="w-10 max-md:hidden">
                <span className="sr-only">Open</span>
              </TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {links.map((link) => (
              <TableRow key={link.id} className="group relative">
                <TableCell className="py-3.5 pl-5 whitespace-normal md:pl-6">
                  <Link
                    href={`/dashboard/links/${link.id}`}
                    className="focus-visible:after:ring-ring/60 font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
                  >
                    {link.title}
                  </Link>
                  <span className="text-muted-foreground block text-xs">{priceText(link)}</span>
                </TableCell>
                <TableCell>
                  <StatusBadge status={linkState(link)} label={LINK_STATE_LABEL[linkState(link)]} />
                </TableCell>
                <TableCell className="tabular max-md:hidden">{link.sales}</TableCell>
                <TableCell className="tabular text-muted-foreground max-md:hidden">{link.remaining ?? "No limit"}</TableCell>
                <TableCell className="tabular pr-5 text-right font-semibold md:pr-2">{restMoney(link.amount_collected, link.currency)}</TableCell>
                <TableCell className="pr-5 max-md:hidden">
                  <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 motion-reduce:transition-none" aria-hidden />
                </TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </div>
    </>
  );
}

// The money links brought in, and which of them brought it.
function Collected({ links, more }: { links: PaymentLink[]; more: boolean }) {
  const { currency, minor, sales, ranked, otherCurrencies } = collectedByLinks(links);
  const best = Number(ranked[0]?.amount_collected ?? 0);
  return (
    <section aria-label="Collected from links" className="bg-vault ring-foil rise-in relative isolate grid grid-cols-1 gap-8 overflow-hidden rounded-[2rem] p-6 md:grid-cols-2 md:p-8">
      <div>
        <h2 className="text-vault-muted text-sm">Collected from links</h2>
        <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]">{restMoney(minor, currency)}</p>
        <p className="text-vault-muted mt-3 text-sm">
          {salesText(sales)}, before fees and refunds.
          {more && ` Counted from your latest ${links.length} links.`}
          {otherCurrencies && ` ${currency.toUpperCase()} only.`}
        </p>
      </div>
      {ranked.length > 0 && (
        <ol className="grid grid-cols-1 content-center gap-3.5" aria-label="Best sellers">
          {ranked.slice(0, 4).map((link) => (
            <li key={link.id} className="text-sm">
              <div className="flex justify-between gap-4">
                <span className="min-w-0 truncate">{link.title}</span>
                <span className="tabular text-vault-muted">{restMoney(link.amount_collected, link.currency)}</span>
              </div>
              <div className="mt-1.5 h-1 rounded-full bg-white/12" aria-hidden>
                <div className="bg-gold h-full rounded-full" style={{ width: `${Math.max(2, (Number(link.amount_collected) / best) * 100)}%` }} />
              </div>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}

function LinksSkeleton() {
  return (
    <div className="space-y-8" aria-busy="true" aria-label="Loading payment links">
      <Skeleton className="h-56 rounded-[2rem]" />
      <Skeleton className="h-80 rounded-3xl" />
    </div>
  );
}
