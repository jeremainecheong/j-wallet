import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { PayOutButton, ScheduleButton } from "@/components/merchant/payOut";
import { Records } from "@/components/merchant/Records";
import { Figure, Figures, Headline, Stage } from "@/components/merchant/Stage";
import { Soon } from "@/components/shell/Soon";
import { Time } from "@/components/Time";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { merchantApi, type Balance, type Hold, type List, type Payout } from "@/lib/merchant/api";
import { balanceView, barShares, type BucketView } from "@/lib/merchant/balance";
import { restMoney } from "@/lib/merchant/format";
import { setAside } from "@/lib/merchant/holds";
import { bankWords, scheduleWords, whyBlocked, worthWatching, type PayoutOptions } from "@/lib/merchant/payOut";
import { payoutStatus } from "@/lib/merchant/words";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Balance & payouts" };

export default function PayoutsPage() {
  return (
    <>
      <PageHeader
        title="Balance & payouts"
        description="Where your money is, and every payout to your bank. Open one to see the orders in it."
      />
      <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Soon>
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
      <Stage aria-label="Balance">
        <div className="grid gap-x-14 gap-y-8 p-6 md:grid-cols-[minmax(0,1.3fr)_minmax(0,1fr)] md:p-8">
          <div>
            <Headline
              label={view.totalOwed ? "You owe" : "Total balance"}
              value={restMoney(view.total.toString(), balance.currency)}
              note={view.totalOwed && "Fees and dispute losses are bigger than your balance. Your next payments pay this down first."}
              testId="merchant-total"
            />
            {mayPayOut && (
              <div className="mt-7 flex flex-wrap items-center gap-x-4 gap-y-3">
                <PayOutButton options={options} />
                {options.blocked && <p className="text-vault-muted max-w-sm text-sm text-pretty">{whyBlocked(options.blocked)}</p>}
              </div>
            )}
          </div>
          <PayoutPlan options={options} mayChange={mayPayOut} />
          <BalanceBar buckets={view.buckets} />
        </div>
        <Figures>
          {view.buckets.map((bucket, i) => (
            <Figure
              key={bucket.key}
              data-testid={`bucket-${bucket.key}`}
              data-owed={bucket.owed}
              label={
                <span className="flex items-center gap-2">
                  <span className={`size-2 rounded-full ${bucket.owed ? "ring-1 ring-white/70" : SWATCH[i]}`} aria-hidden />
                  {bucket.label}
                </span>
              }
              value={restMoney(bucket.amount.toString(), balance.currency)}
              note={bucket.hint}
            />
          ))}
        </Figures>
      </Stage>

      {holds.data.length > 0 && (
        <Card className="rise-in">
          <CardHeader>
            <CardTitle>
              <h2>Money set aside</h2>
            </CardTitle>
            <CardDescription>Kept back for now in case a buyer needs it back. It is still yours.</CardDescription>
          </CardHeader>
          <CardContent>
            <ul className="divide-y border-y">
              {setAside(holds.data).map(({ key, reason, href, amount, currency, parts, from }) => (
                <li key={key} className="flex items-start justify-between gap-4 py-4">
                  <span className="min-w-0">
                    {href ? (
                      <Link href={href} className="font-medium underline underline-offset-4">
                        {reason}
                      </Link>
                    ) : (
                      <span className="font-medium">{reason}</span>
                    )}
                    <span className="text-muted-foreground mt-0.5 block text-sm text-pretty">
                      {from ? (
                        <>
                          {parts > 1 ? `Yours again in ${parts} parts, the first ` : "Yours again "}
                          <Time at={from} />
                        </>
                      ) : (
                        "Yours again once this is settled"
                      )}
                    </span>
                  </span>
                  <span className="tabular shrink-0 font-semibold">{restMoney(amount, currency)}</span>
                </li>
              ))}
            </ul>
          </CardContent>
        </Card>
      )}

      <section aria-labelledby="sent" className="rise-in" style={{ "--i": 1 } as React.CSSProperties}>
        <h2 id="sent" className="font-display mb-3 text-2xl">
          Sent to your bank
        </h2>
        {payouts.data.length === 0 ? (
          <div className="flex flex-col items-center border-t px-6 py-12 text-center">
            <ArtIcon name="bank" className="mb-5 size-32" />
            <p className="text-muted-foreground max-w-sm text-pretty">No payouts yet. Once we have checked your details, your sales go to your bank from here.</p>
          </div>
        ) : (
          <Records
            what="Payout"
            rows={payouts.data.map((payout) => ({
              ...(payout.method === "instant" && { note: "Instant", phoneNote: "Instant" }),
              id: payout.id,
              href: `/dashboard/payouts/${payout.id}`,
              name: <Time at={payout.created} day />,
              status: <StatusBadge status={payout.status} label={payoutStatus(payout.status)} />,
              when: <Time at={payout.created} />,
              amount: restMoney(payout.amount, payout.currency),
            }))}
          />
        )}
      </section>
    </>
  );
}

// Where the money goes and when, with the way to change it.
function PayoutPlan({ options, mayChange }: { options: PayoutOptions; mayChange: boolean }) {
  const { schedule, bank } = options;
  return (
    <dl className="grid content-start gap-5 md:border-l md:border-white/12 md:pl-10">
      <div>
        <dt className="text-vault-muted text-sm">Payouts go out</dt>
        <dd className="mt-1 flex flex-wrap items-center justify-between gap-x-4 gap-y-2 text-lg font-semibold tracking-tight">
          {scheduleWords(schedule)}
          {mayChange && <ScheduleButton schedule={schedule} />}
        </dd>
        {schedule.next_run && (
          <dd className="text-vault-muted text-sm">
            Next one <Time at={Date.parse(schedule.next_run) / 1000} />
          </dd>
        )}
      </div>
      <div className="border-t border-white/12 pt-5">
        <dt className="text-vault-muted text-sm">To</dt>
        <dd className="mt-1 text-lg font-semibold tracking-tight">{bank ? bankWords(bank) : "Your bank account, once it is set up"}</dd>
        {options.blocked_until && (
          <dd className="text-vault-muted text-sm">
            New account. Payouts start again <Time at={Date.parse(options.blocked_until) / 1000} />
          </dd>
        )}
      </div>
    </dl>
  );
}

// Brightest is the money closest to the shop's bank.
const SWATCH = ["bg-[#f7e8ae]", "bg-[#c3cfe0]", "bg-white/40", "bg-white/20"];

// One bar split by bucket, so the shape of the balance reads at a glance.
// Owed buckets take no room: they are shown in the figures below.
function BalanceBar({ buckets }: { buckets: BucketView[] }) {
  const shares = barShares(buckets);
  if (shares.every((v) => v === 0)) return <div className="h-3 rounded-full bg-white/10 md:col-span-2" aria-hidden />;
  return (
    <div className="flex h-3 gap-1 md:col-span-2" aria-hidden>
      {shares.map((share, i) => (share > 0 ? <span key={buckets[i].key} className={`bar-grow min-w-1.5 rounded-full ${SWATCH[i]}`} style={{ flexGrow: share }} /> : null))}
    </div>
  );
}
