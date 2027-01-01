import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft, Download } from "@/components/icons";
import { PayoutLines } from "@/components/merchant/PayoutLines";
import { Time } from "@/components/Time";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { PayoutProgress } from "@/components/merchant/PayoutProgress";
import { Headline, Stage } from "@/components/merchant/Stage";
import { WithMerchant } from "@/components/merchant/guard";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type List, type PayoutDetail, type PayoutTransaction } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { bankWords, worthWatching } from "@/lib/merchant/payOut";
import { summaryLines } from "@/lib/merchant/payouts";
import { payoutStatus } from "@/lib/merchant/words";

type Props = { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> };

const STEP = 50;
const MOST = 1000; // what the API gives in one answer; the spreadsheet has them all

export default function PayoutPage({ params, searchParams }: Props) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/payouts">
          <ChevronLeft /> Balance & payouts
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
        <WithMerchant>{() => Detail({ params, searchParams })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Detail({ params, searchParams }: Props) {
  const [{ id }, { show }] = await Promise.all([params, searchParams]);
  const shown = Math.min(Math.max(Number.parseInt(String(show), 10) || STEP, STEP), MOST);
  const path = `/v1/payouts/${encodeURIComponent(id)}`;
  let payout: PayoutDetail;
  let lines: List<PayoutTransaction>;
  try {
    [payout, lines] = await Promise.all([merchantApi<PayoutDetail>(path), merchantApi<List<PayoutTransaction>>(`${path}/transactions?limit=${shown}`)]);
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
  const total = payout.summary.transaction_count;
  return (
    <>
      {worthWatching(payout) && <KeepFresh />}
      <Stage aria-label="Payout" className="grid items-start gap-x-14 gap-y-9 p-6 md:grid-cols-2 md:p-8">
        <div>
          <Headline
            as="h1"
            label={
              <>
                Payout from <Time at={payout.created} day />
              </>
            }
            value={restMoney(payout.amount, payout.currency)}
            testId="payout-amount"
          />
          <div className="mt-4 flex flex-wrap items-center gap-x-3 gap-y-2 text-sm">
            <StatusBadge status={payout.status} label={payoutStatus(payout.status)} onVault />
            {payout.paid_at && (
              <span className="text-vault-muted">
                Arrived <Time at={payout.paid_at} />
              </span>
            )}
            {!payout.reconciled && <Badge variant="gold">Still being checked</Badge>}
          </div>
          {payout.failure_code && (
            <p className="mt-5 max-w-md text-sm text-pretty">Your bank turned this payout away ({statusLabel(payout.failure_code)}). The money goes back to your balance and out with your next payout.</p>
          )}
          <Button asChild variant="gold" size="lg" className="mt-7">
            {/* A file, not a page: the browser saves it and stays here. */}
            <a href={`/dashboard/payouts/${payout.id}/csv`}>
              <Download /> Download spreadsheet
            </a>
          </Button>
        </div>
        <dl className="max-md:border-t max-md:border-white/12 max-md:pt-5">
          {summaryLines(payout.summary).map((line) => (
            <div key={line.key} className="flex flex-wrap items-baseline justify-between gap-x-4 py-2" data-testid={`sum-${line.key}`}>
              <dt>
                {line.label}
                {line.note && <span className="text-vault-muted ml-2 text-sm">{line.note}</span>}
              </dt>
              <dd className="tabular font-medium">{restMoney(line.amount, payout.currency)}</dd>
            </div>
          ))}
          <div className="mt-3 flex flex-wrap items-baseline justify-between gap-x-4 border-t border-white/25 pt-4 text-lg font-semibold tracking-tight">
            <dt>{payout.status === "paid" ? "Reached your bank" : payout.status === "failed" || payout.status === "released" ? "Did not reach your bank" : "Goes to your bank"}</dt>
            <dd className="tabular">{restMoney(payout.amount, payout.currency)}</dd>
          </div>
        </dl>
      </Stage>

      <section aria-label="Where it is" className="rise-in grid gap-x-14 gap-y-8 border-y py-8 sm:grid-cols-2" style={{ "--i": 1 } as React.CSSProperties}>
        <PayoutProgress payout={payout} />
        <div className="space-y-5">
          <dl className="space-y-5">
            <div>
              <dt className="text-muted-foreground text-sm">To</dt>
              <dd className="mt-0.5 text-lg font-semibold tracking-tight">{bankWords({ name: payout.bank_name, last4: payout.bank_last4 })}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground text-sm">Speed</dt>
              <dd className="mt-0.5 text-lg font-semibold tracking-tight">
                {payout.method === "instant" ? "Instant" : "Standard"}, {payout.fee > 0 ? `${restMoney(payout.fee, payout.currency)} fee` : "free"}
              </dd>
            </div>
          </dl>
          {slowed && (
            <p className="bg-accent rounded-[0.875rem] px-4 py-3 text-pretty">
              Your bank could not take it instantly, so it {payout.paid_at ? "went" : "is going"} the usual way. No fee
              {payout.waived_fee > 0 && `: ${restMoney(payout.waived_fee, payout.currency)} is back in your balance`}.
            </p>
          )}
        </div>
      </section>

      <section aria-labelledby="payout-lines" className="rise-in space-y-4" style={{ "--i": 1 } as React.CSSProperties}>
        <div className="space-y-1">
          <h2 id="payout-lines" className="font-display text-2xl">
            Everything in it
          </h2>
          <p className="text-muted-foreground">Oldest first. The amounts on the right add up to the payout.</p>
        </div>
        <div>
          <PayoutLines lines={lines.data} />
          {lines.has_more && (
            <div className="border-t p-3 text-center">
              {shown < MOST ? (
                <Button asChild variant="ghost">
                  <Link href={`?show=${Math.min(shown < 200 ? shown + STEP * 3 : MOST, MOST)}`} scroll={false} replace>
                    Show more of {total.toLocaleString("en-US")}
                  </Link>
                </Button>
              ) : (
                <p className="text-muted-foreground py-2 text-sm">
                  These are the first {MOST.toLocaleString("en-US")} of {total.toLocaleString("en-US")}. The spreadsheet has all of them.
                </p>
              )}
            </div>
          )}
        </div>
        <p className="text-muted-foreground text-xs">
          Payout number <span className="font-mono break-all">{payout.id}</span>
        </p>
      </section>
    </>
  );
}
