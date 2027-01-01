import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { NewLinkDialog } from "@/components/links/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { Bars, Headline, Tally } from "@/components/merchant/Stage";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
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
      <Soon fallback={<LinksSkeleton />}>
        <WithMerchant>{() => Links()}</WithMerchant>
      </Soon>
    </>
  );
}

async function Links() {
  const { data: links, has_more: more } = await merchantApi<List<PaymentLink>>("/v1/payment_links?limit=100");
  if (links.length === 0) {
    return (
      <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="card" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[0.95]">Put something on sale</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          A class, a cake, a tip jar. Name it, set a price, and send the link or print its code. Buyers need no app and no account.
        </p>
      </div>
    );
  }
  return (
    <>
      <Collected links={links} more={more} />
      <div className="rise-in" style={{ "--i": 1 } as React.CSSProperties}>
        <Table>
          <TableHeader className="max-md:sr-only">
            <TableRow>
              <TableHead>For sale</TableHead>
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
                <TableCell className="py-3.5 whitespace-normal">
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
                <TableCell className="tabular text-right font-semibold">{restMoney(link.amount_collected, link.currency)}</TableCell>
                <TableCell className="max-md:hidden">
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
  return (
    <Tally aria-label="Collected from links" className="md:items-start">
      <Headline
        label="Collected from links"
        value={restMoney(minor, currency)}
        note={`${salesText(sales)}, before fees and refunds.${more ? ` Counted from your latest ${links.length} links.` : ""}${otherCurrencies ? ` ${currency.toUpperCase()} only.` : ""}`}
      />
      {ranked.length > 0 && (
        <Bars label="Best sellers" rows={ranked.slice(0, 4).map((link) => ({ key: link.id, name: link.title, value: restMoney(link.amount_collected, link.currency), size: Number(link.amount_collected) }))} />
      )}
    </Tally>
  );
}

function LinksSkeleton() {
  return (
    <div className="space-y-8" aria-busy="true" aria-label="Loading payment links">
      <Skeleton className="h-56 rounded-[1.75rem]" />
      <Skeleton className="h-80 rounded-[1.75rem]" />
    </div>
  );
}
