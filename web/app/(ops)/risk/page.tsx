import type { Metadata } from "next";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Records } from "@/components/merchant/Records";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { RiskTabs } from "@/components/ops/RiskTabs";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { Card } from "@/components/ui/card";
import { opsQuery } from "@/lib/ops/client";
import { formatAge, formatMoney, formatTime, secondsBetween } from "@/lib/ops/format";
import { OPERATIONS, RISK_PAGE, STATUSES, type RiskReviewRow, type RiskSummary } from "@/lib/ops/risk";

export const metadata: Metadata = { title: "Fraud" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function RiskPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <h1 className={styles.pageTitle}>Fraud</h1>
      <p className={styles.lead}>
        Payments, transfers, top-ups and payouts that did not look right. A person decides about each one, and somebody is waiting for every
        answer.
      </p>
      <Suspense fallback={<Loading />}>
        <RiskContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function RiskContent({ searchParams }: { searchParams: SearchParams }) {
  const view = (await searchParams).view === "settled" ? "SETTLED" : "OPEN";
  let data: { riskSummary: RiskSummary; riskReviews: RiskReviewRow[] };
  try {
    data = await opsQuery(RISK_PAGE, { view });
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <>
      <Summary summary={data.riskSummary} />
      <RiskTabs active={view === "OPEN" ? "waiting" : "settled"} />
      <Reviews rows={data.riskReviews} open={view === "OPEN"} />
    </>
  );
}

function Summary({ summary }: { summary: RiskSummary }) {
  const { waiting, oldestWaitingAt, checked, held, stopped, degraded } = summary;
  const day = [
    ["Checked", checked],
    ["Let through", checked - held - stopped],
    ["Kept waiting", held],
    ["Stopped", stopped],
  ] as const;
  return (
    <section aria-label="Waiting for a decision" className="bg-vault ring-foil rounded-[2rem] p-6 md:p-8">
      {waiting === 0 ? (
        <div className="flex flex-wrap items-center gap-5">
          <ArtIcon name="shield" className="size-24" />
          <div>
            <h2 className="font-display text-2xl">Nobody is waiting</h2>
            <p className="text-vault-muted mt-1">Every review has an answer.</p>
          </div>
        </div>
      ) : (
        <>
          <h2 className="text-vault-muted text-sm">Waiting for a decision</h2>
          <p className="mt-1 text-[2.2rem] leading-tight font-semibold tracking-tight md:text-[3rem]">
            {waiting} {waiting === 1 ? "review" : "reviews"}
          </p>
          {oldestWaitingAt && (
            <p className="text-vault-muted mt-1 text-sm">The longest wait is {formatAge(secondsBetween(oldestWaitingAt, new Date()))}.</p>
          )}
        </>
      )}
      <h3 className="text-vault-muted mt-7 text-xs font-semibold tracking-[0.08em] uppercase">Since this time yesterday</h3>
      <dl className="mt-3 grid grid-cols-2 gap-x-6 gap-y-4 md:grid-cols-4">
        {day.map(([label, count]) => (
          <div key={label}>
            <dt className="text-vault-muted text-sm">{label}</dt>
            <dd className="tabular font-semibold">{count.toLocaleString("en-US")}</dd>
          </div>
        ))}
      </dl>
      {degraded > 0 && (
        <p className="text-vault-muted mt-5 text-sm">
          {degraded.toLocaleString("en-US")} of these were decided by amount alone, because the checks could not read what they needed in time.
        </p>
      )}
    </section>
  );
}

function Reviews({ rows, open }: { rows: RiskReviewRow[]; open: boolean }) {
  if (rows.length === 0) return <Empty>{open ? "Nothing to decide." : "Nothing has been decided yet."}</Empty>;
  const now = new Date();
  return (
    <Card className="py-0">
      <Records
        what={open ? "What waits" : "What it was"}
        whenLabel={open ? "Waiting for" : "Settled"}
        rows={rows.map((row) => ({
          id: row.id,
          href: `/risk/reviews/${row.id}`,
          name: `${OPERATIONS[row.operation]}${row.merchantName ? `, ${row.merchantName}` : ""}`,
          note: row.reasons[0]?.text,
          phoneNote: row.reasons[0]?.text,
          status: <StatusBadge status={row.status === "OPEN" ? "pending" : row.status} label={open ? `Score ${row.score}` : STATUSES[row.status]} />,
          when: open ? formatAge(secondsBetween(row.createdAt, now)) : formatTime(row.decidedAt),
          amount: formatMoney(row.amountMinor, row.currency),
        }))}
      />
    </Card>
  );
}
