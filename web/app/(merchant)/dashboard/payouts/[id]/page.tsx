import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft, Download } from "@/components/icons";
import { PayoutLines } from "@/components/merchant/PayoutLines";
import { Time } from "@/components/Time";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { PayoutProgress } from "@/components/merchant/PayoutProgress";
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
      <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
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
      <section aria-label="Payout" className="bg-vault ring-foil rise-in rounded-[2rem] p-6 md:p-8">
        <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-5">
          <div className="min-w-0">
            <h1 className="text-vault-muted text-sm">
              Payout from <Time at={payout.created} day />
            </h1>
            <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]" data-testid="payout-amount">
              {restMoney(payout.amount, payout.currency)}
            </p>
            <div className="mt-4 flex flex-wrap items-center gap-x-3 gap-y-2 text-sm">
              <StatusBadge status={payout.status} label={payoutStatus(payout.status)} onVault />
              {payout.paid_at && (
                <span className="text-vault-muted">
                  Arrived <Time at={payout.paid_at} />
                </span>
              )}
              {!payout.reconciled && <Badge variant="gold">Still being checked</Badge>}
            </div>
          </div>
          <Button asChild variant="gold">
            {/* A file, not a page: the browser saves it and stays here. */}
            <a href={`/dashboard/payouts/${payout.id}/csv`}>
              <Download /> Download spreadsheet
            </a>
          </Button>
        </div>
        {payout.failure_code && (
          <p className="mt-5 max-w-xl text-sm">Your bank turned this payout away ({statusLabel(payout.failure_code)}). The money goes back to your balance and out with your next payout.</p>
        )}
        <dl className="mt-7 border-t border-white/12 pt-5 text-sm">
          {summaryLines(payout.summary).map((line) => (
            <div key={line.key} className="flex flex-wrap items-baseline justify-between gap-x-4 py-1.5" data-testid={`sum-${line.key}`}>
              <dt>
                {line.label}
                {line.note && <span className="text-vault-muted ml-2 text-xs">{line.note}</span>}
              </dt>
              <dd className="tabular font-medium">{restMoney(line.amount, payout.currency)}</dd>
            </div>
          ))}
          <div className="mt-3 flex flex-wrap items-baseline justify-between gap-x-4 border-t border-white/12 pt-4 text-base font-semibold">
            <dt>{payout.status === "paid" ? "Reached your bank" : payout.status === "failed" || payout.status === "released" ? "Did not reach your bank" : "Goes to your bank"}</dt>
            <dd className="tabular">{restMoney(payout.amount, payout.currency)}</dd>
          </div>
        </dl>
      </section>

      <section aria-label="Where it is" className="surface rise-in grid gap-x-10 gap-y-6 p-6 text-sm sm:grid-cols-2">
        <PayoutProgress payout={payout} />
        <div className="space-y-5">
          <dl className="space-y-4">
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
          </dl>
          {slowed && (
            <p className="bg-muted rounded-2xl px-4 py-3 text-pretty">
              Your bank could not take it instantly, so it {payout.paid_at ? "went" : "is going"} the usual way. No fee
              {payout.waived_fee > 0 && `: ${restMoney(payout.waived_fee, payout.currency)} is back in your balance`}.
            </p>
          )}
        </div>
      </section>

      <section aria-labelledby="payout-lines" className="rise-in space-y-4" style={{ "--i": 1 } as React.CSSProperties}>
        <div className="space-y-1">
          <h2 id="payout-lines" className="font-display text-xl">
            Everything in it
          </h2>
          <p className="text-muted-foreground text-sm">Oldest first. The last column adds up to the payout.</p>
        </div>
        <div className="surface overflow-hidden">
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
