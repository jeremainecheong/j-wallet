import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { merchantApi, type Balance, type Hold, type List, type Payout } from "@/lib/merchant/api";
import { balanceView, barShares, type BucketView } from "@/lib/merchant/balance";
import { restMoney, unixTime } from "@/lib/merchant/format";

export const metadata: Metadata = { title: "Balance & payouts" };

export default function PayoutsPage() {
  return (
    <>
      <PageHeader
        title="Balance & payouts"
        description="Where your money is, and every payout to your bank with what it was made of. Payouts run daily and take the whole available balance."
      />
      <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Content() {
  const [balance, payouts, holds] = await Promise.all([
    merchantApi<Balance>("/v1/balance?currency=usd"),
    merchantApi<List<Payout>>("/v1/payouts?limit=50"),
    merchantApi<List<Hold>>("/v1/holds?status=active"),
  ]);
  const view = balanceView(balance);
  return (
    <>
      <section aria-label="Balance" className="bg-vault ring-foil rise-in rounded-[2rem] p-6 md:p-8">
        <h2 className="text-vault-muted text-sm">{view.totalOwed ? "You owe" : "Total balance"}</h2>
        <p className="tabular mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]" data-testid="merchant-total">
          {restMoney(view.total.toString(), balance.currency)}
        </p>
        {view.totalOwed && (
          <p className="text-vault-muted mt-3 max-w-md text-sm">
            Fees and dispute losses are bigger than your balance. Your next payments pay this down first.
          </p>
        )}
        <BalanceBar buckets={view.buckets} />
        <dl className="mt-6 grid gap-x-6 gap-y-5 sm:grid-cols-2 lg:grid-cols-4">
          {view.buckets.map((bucket, i) => (
            <div key={bucket.key} className="max-sm:grid max-sm:grid-cols-[1fr_auto] max-sm:gap-x-4" data-testid={`bucket-${bucket.key}`} data-owed={bucket.owed}>
              <dt className="text-vault-muted flex items-center gap-2 text-sm">
                <span className={`size-2 rounded-full ${bucket.owed ? "ring-1 ring-white/70" : SWATCH[i]}`} aria-hidden />
                {bucket.label}
              </dt>
              <dd className="tabular text-xl font-semibold tracking-tight sm:mt-1">{restMoney(bucket.amount.toString(), balance.currency)}</dd>
              <dd className="text-vault-muted text-xs max-sm:col-span-2">{bucket.hint}</dd>
            </div>
          ))}
        </dl>
      </section>

      {holds.data.length > 0 && (
        <Card className="pb-0">
          <CardHeader>
            <CardTitle>Active holds</CardTitle>
            <CardDescription>Money set aside for disputes, reserves or a manual hold. It is still yours.</CardDescription>
          </CardHeader>
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead className="pl-6">Kind</TableHead>
                <TableHead>Amount</TableHead>
                <TableHead>Reason</TableHead>
                <TableHead className="pr-6">Releases</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {holds.data.map((hold) => (
                <TableRow key={hold.id}>
                  <TableCell className="pl-6">{statusLabel(hold.kind)}</TableCell>
                  <TableCell className="tabular">{restMoney(hold.amount, hold.currency)}</TableCell>
                  <TableCell className="text-muted-foreground">
                    {hold.source_type === "dispute" && hold.source ? (
                      <Link href={`/dashboard/disputes/${hold.source}`} className="hover:underline">
                        {hold.reason || "Dispute"}
                      </Link>
                    ) : (
                      hold.reason || "—"
                    )}
                  </TableCell>
                  <TableCell className="text-muted-foreground pr-6">{hold.release_after ? unixTime(hold.release_after) : "When resolved"}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </Card>
      )}

      <Card className="py-0">
        {payouts.data.length === 0 ? (
          <CardContent className="text-muted-foreground flex flex-col items-center px-6 py-12 text-center text-sm text-balance">
            <ArtIcon name="bank" className="text-foreground mb-4 size-32" />
            No payouts yet. The daily payout sends your available balance once your account is onboarded.
          </CardContent>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead className="pl-6">Payout</TableHead>
                <TableHead>Amount</TableHead>
                <TableHead>Status</TableHead>
                <TableHead className="hidden md:table-cell">Items</TableHead>
                <TableHead className="hidden md:table-cell">Created</TableHead>
                <TableHead className="w-10" />
              </TableRow>
            </TableHeader>
            <TableBody>
              {payouts.data.map((payout) => (
                <TableRow key={payout.id} className="group">
                  <TableCell className="pl-6 font-mono text-xs">
                    <Link href={`/dashboard/payouts/${payout.id}`} className="hover:underline">
                      {payout.id}
                    </Link>
                  </TableCell>
                  <TableCell className="tabular font-medium">{restMoney(payout.amount, payout.currency)}</TableCell>
                  <TableCell>
                    <StatusBadge status={payout.status} />
                  </TableCell>
                  <TableCell className="tabular text-muted-foreground hidden md:table-cell">{payout.component_count}</TableCell>
                  <TableCell className="text-muted-foreground hidden md:table-cell">{unixTime(payout.created)}</TableCell>
                  <TableCell>
                    <Link href={`/dashboard/payouts/${payout.id}`} aria-label={`Open payout ${payout.id}`}>
                      <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5" />
                    </Link>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </Card>
    </>
  );
}

// Brightest is the money closest to the shop's bank.
const SWATCH = ["bg-white", "bg-white/60", "bg-white/35", "bg-white/18"];

// One bar split by bucket, so the shape of the balance reads at a glance.
// Owed buckets take no room: they are shown in the legend below.
function BalanceBar({ buckets }: { buckets: BucketView[] }) {
  const shares = barShares(buckets);
  if (shares.every((v) => v === 0)) return <div className="mt-7 h-3 rounded-full bg-white/10" aria-hidden />;
  return (
    <div className="mt-7 flex h-3 gap-1" aria-hidden>
      {shares.map((share, i) => (share > 0 ? <span key={buckets[i].key} className={`bar-grow min-w-1.5 rounded-full ${SWATCH[i]}`} style={{ flexGrow: share }} /> : null))}
    </div>
  );
}
