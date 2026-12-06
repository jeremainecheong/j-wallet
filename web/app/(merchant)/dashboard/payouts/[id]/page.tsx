import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { MerchantApiError, merchantApi, type PayoutDetail } from "@/lib/merchant/api";
import { restMoney, unixTime } from "@/lib/merchant/format";

type Params = Promise<{ id: string }>;

export default function PayoutPage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/payouts">
          <ChevronLeft /> Balance & payouts
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
        <WithMerchant>{() => Detail({ params })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Detail({ params }: { params: Params }) {
  const { id } = await params;
  let payout: PayoutDetail;
  try {
    payout = await merchantApi<PayoutDetail>(`/v1/payouts/${encodeURIComponent(id)}`);
  } catch (error) {
    if (!(error instanceof MerchantApiError && (error.status === 404 || error.status === 400))) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>Payout not found</CardTitle>
          <CardDescription>No payout with id {id} belongs to this merchant.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  return (
    <>
      <Card>
        <CardHeader>
          <CardDescription className="font-mono text-xs">{payout.id}</CardDescription>
          <CardTitle className="tabular flex flex-wrap items-center gap-3 text-3xl font-semibold">
            {restMoney(payout.amount, payout.currency)} <StatusBadge status={payout.status} />
            {payout.reconciled ? <Badge variant="success">Fully explained</Badge> : <Badge variant="warning">Not fully explained</Badge>}
          </CardTitle>
        </CardHeader>
        <CardContent>
          <dl className="grid gap-4 text-sm sm:grid-cols-3">
            <div>
              <dt className="text-muted-foreground text-xs">Created</dt>
              <dd>{unixTime(payout.created)}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground text-xs">Destination</dt>
              <dd className="font-mono text-xs">{payout.destination ?? "—"}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground text-xs">Failure</dt>
              <dd>{payout.failure_code ?? "—"}</dd>
            </div>
          </dl>
        </CardContent>
      </Card>
      <Card className="pb-0">
        <CardHeader>
          <CardTitle>What this payout is made of</CardTitle>
          <CardDescription>Each capture, fee, refund and release, so the bank deposit can be matched line by line.</CardDescription>
        </CardHeader>
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="pl-6">Kind</TableHead>
              <TableHead>Source</TableHead>
              <TableHead className="pr-6 text-right">Amount</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {payout.components.map((c, i) => (
              <TableRow key={`${c.source}-${i}`}>
                <TableCell className="pl-6">{statusLabel(c.kind)}</TableCell>
                <TableCell className="font-mono text-xs">
                  {c.source_type === "order" ? (
                    <Link href={`/dashboard/orders/${c.source}`} className="hover:underline">
                      {c.source}
                    </Link>
                  ) : (
                    `${c.source_type}:${c.source}`
                  )}
                </TableCell>
                <TableCell className="tabular pr-6 text-right">{restMoney(c.amount, payout.currency)}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </Card>
    </>
  );
}
