import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { PayOutButton, ScheduleButton } from "@/components/merchant/payOut";
import { Records } from "@/components/merchant/Records";
import { Time } from "@/components/Time";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { merchantApi, type Balance, type Hold, type List, type Payout } from "@/lib/merchant/api";
import { balanceView, barShares, type BucketView } from "@/lib/merchant/balance";
import { restMoney } from "@/lib/merchant/format";
import { bankWords, scheduleWords, whyBlocked, worthWatching, type PayoutOptions } from "@/lib/merchant/payOut";
import { holdReason, payoutStatus } from "@/lib/merchant/words";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Balance & payouts" };

export default function PayoutsPage() {
  return (
    <>
      <PageHeader
        title="Balance & payouts"
        description="Where your money is, and every payout to your bank with what it was made of."
      />
      <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Content() {
  const [balance, payouts, holds, options, team] = await Promise.all([
    merchantApi<Balance>("/v1/balance?currency=usd"),
    merchantApi<List<Payout>>("/v1/payouts?limit=50"),
    merchantApi<List<Hold>>("/v1/holds?status=active"),
    merchantApi<PayoutOptions>("/app/payouts/options"),
    currentTeam(),
  ]);
  const view = balanceView(balance);
  const mayPayOut = can(team, "payouts.manage");
  return (
    <>
      {payouts.data.some(worthWatching) && <KeepFresh />}
      <section aria-label="Balance" className="bg-vault ring-foil rise-in rounded-[2rem] p-6 md:p-8">
        <h2 className="text-vault-muted text-sm">{view.totalOwed ? "You owe" : "Total balance"}</h2>
        <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]" data-testid="merchant-total">
          {restMoney(view.total.toString(), balance.currency)}
        </p>
        {view.totalOwed && (
          <p className="text-vault-muted mt-3 max-w-md text-sm">
            Fees and dispute losses are bigger than your balance. Your next payments pay this down first.
          </p>
        )}
        {mayPayOut && (
          <div className="mt-6 flex flex-wrap items-center gap-x-4 gap-y-3">
            <PayOutButton options={options} />
            {options.blocked && <p className="text-vault-muted max-w-sm text-sm text-pretty">{whyBlocked(options.blocked)}</p>}
          </div>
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

      <PayoutPlan options={options} mayChange={mayPayOut} />

      {holds.data.length > 0 && (
        <Card className="pb-0">
          <CardHeader>
            <CardTitle>
              <h2>Money set aside</h2>
            </CardTitle>
            <CardDescription>Kept back for now in case a buyer needs it back. It is still yours.</CardDescription>
          </CardHeader>
          <CardContent className="pb-6">
            <ul className="divide-y text-sm">
              {holds.data.map((hold) => (
                <li key={hold.id} className="flex items-start justify-between gap-4 py-3">
                  <span className="min-w-0">
                    {hold.source_type === "dispute" && hold.source ? (
                      <Link href={`/dashboard/disputes/${hold.source}`} className="font-medium underline underline-offset-4">
                        {holdReason(hold)}
                      </Link>
                    ) : (
                      <span className="font-medium">{holdReason(hold)}</span>
                    )}
                    <span className="text-muted-foreground mt-1 block text-xs">
                      {hold.release_after ? (
                        <>
                          Yours again <Time at={hold.release_after} />
                        </>
                      ) : (
                        "Yours again once this is settled"
                      )}
                    </span>
                  </span>
                  <span className="tabular shrink-0 font-medium">{restMoney(hold.amount, hold.currency)}</span>
                </li>
              ))}
            </ul>
          </CardContent>
        </Card>
      )}

      <Card className="py-0">
        {payouts.data.length === 0 ? (
          <CardContent className="text-muted-foreground flex flex-col items-center px-6 py-12 text-center text-sm text-balance">
            <ArtIcon name="bank" className="text-foreground mb-4 size-32" />
            No payouts yet. Once we have checked your details, your sales go to your bank from here.
          </CardContent>
        ) : (
          <Records
            what="Payout"
            rows={payouts.data.map((payout) => ({
              ...about(payout),
              id: payout.id,
              href: `/dashboard/payouts/${payout.id}`,
              name: <Time at={payout.created} day />,
              status: <StatusBadge status={payout.status} label={payoutStatus(payout.status)} />,
              when: <Time at={payout.created} />,
              amount: restMoney(payout.amount, payout.currency),
            }))}
          />
        )}
      </Card>
    </>
  );
}

function about({ component_count: count, method }: Payout) {
  const words = `${method === "instant" ? "Instant, made" : "Made"} of ${count} ${count === 1 ? "item" : "items"}`;
  return { note: words, phoneNote: words };
}

// Where the money goes and when, with the way to change it.
function PayoutPlan({ options, mayChange }: { options: PayoutOptions; mayChange: boolean }) {
  const { schedule, bank } = options;
  return (
    <Card>
      <CardContent>
        <dl className="grid gap-x-8 gap-y-5 text-sm sm:grid-cols-2">
          <div>
            <dt className="text-muted-foreground">Payouts go out</dt>
            <dd className="mt-1 flex flex-wrap items-center gap-x-4 gap-y-2 font-medium">
              {scheduleWords(schedule)}
              {mayChange && <ScheduleButton schedule={schedule} />}
            </dd>
            {schedule.next_run && (
              <dd className="text-muted-foreground mt-1 text-xs">
                Next one <Time at={Date.parse(schedule.next_run) / 1000} />
              </dd>
            )}
          </div>
          <div>
            <dt className="text-muted-foreground">To</dt>
            <dd className="mt-1 font-medium">{bank ? bankWords(bank) : "Your bank account, once it is set up"}</dd>
            {options.blocked_until && (
              <dd className="text-muted-foreground mt-1 text-xs">
                New account. Payouts start again <Time at={Date.parse(options.blocked_until) / 1000} />
              </dd>
            )}
          </div>
        </dl>
      </CardContent>
    </Card>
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
