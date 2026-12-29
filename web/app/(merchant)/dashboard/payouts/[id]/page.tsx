import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { Time } from "@/components/Time";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { PayoutProgress } from "@/components/merchant/PayoutProgress";
import { WithMerchant } from "@/components/merchant/guard";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type PayoutDetail } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { bankWords, worthWatching } from "@/lib/merchant/payOut";
import { payoutLine, payoutStatus } from "@/lib/merchant/words";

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
          <CardTitle>
            <h1>Payout not found</h1>
          </CardTitle>
          <CardDescription>This business has no such payout. Check the link, or look for it in your payouts.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const slowed = payout.requested_method === "instant" && payout.method === "standard";
  return (
    <>
      {worthWatching(payout) && <KeepFresh />}
      <Card>
        <CardHeader>
          <CardTitle className="space-y-2">
            <h1 className="text-muted-foreground text-sm font-normal">
              Payout from <Time at={payout.created} />
            </h1>
            <p className="tabular flex flex-wrap items-center gap-3 text-3xl font-semibold">
              {restMoney(payout.amount, payout.currency)} <StatusBadge status={payout.status} label={payoutStatus(payout.status)} />
              {!payout.reconciled && <Badge variant="warning">Still being checked</Badge>}
            </p>
          </CardTitle>
        </CardHeader>
        <CardContent className="space-y-5 text-sm">
          {slowed && (
            <p className="bg-muted rounded-2xl px-4 py-3 text-pretty">
              Your bank could not take it instantly, so it {payout.paid_at ? "went" : "is going"} the usual way. No fee{payout.waived_fee > 0 && `: ${restMoney(payout.waived_fee, payout.currency)} is back in your balance`}.
            </p>
          )}
          <PayoutProgress payout={payout} />
          {payout.failure_code && <p>Your bank turned this payout away ({statusLabel(payout.failure_code)}). The money is back in your balance.</p>}
          <dl className="grid gap-4 sm:grid-cols-2">
            <div>
              <dt className="text-muted-foreground text-xs">To</dt>
              <dd className="mt-1">{bankWords({ name: payout.bank_name, last4: payout.bank_last4 })}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground text-xs">Speed</dt>
              <dd className="mt-1">
                {payout.method === "instant" ? "Instant" : "Standard"}, {payout.fee > 0 ? `${restMoney(payout.fee, payout.currency)} fee` : "free"}
              </dd>
            </div>
            <div className="sm:col-span-2">
              <dt className="text-muted-foreground text-xs">Payout number</dt>
              <dd className="mt-1 font-mono text-xs break-all">{payout.id}</dd>
            </div>
          </dl>
        </CardContent>
      </Card>
      <Card>
        <CardHeader>
          <CardTitle>
            <h2>What this payout is made of</h2>
          </CardTitle>
          <CardDescription>Every line adds up to the amount that reaches your bank.</CardDescription>
        </CardHeader>
        <CardContent>
          <ul className="divide-y text-sm">
            {payout.components.map((line, i) => (
              <li key={`${line.source}-${i}`} className="flex items-baseline justify-between gap-4 py-3">
                {line.source_type === "order" ? (
                  <Link href={`/dashboard/orders/${line.source}`} className="min-w-0 underline underline-offset-4">
                    {payoutLine(line.kind)}
                  </Link>
                ) : (
                  <span className="min-w-0">{payoutLine(line.kind)}</span>
                )}
                <span className="tabular shrink-0 font-medium">{restMoney(line.amount, payout.currency)}</span>
              </li>
            ))}
          </ul>
        </CardContent>
      </Card>
    </>
  );
}
