import type { Metadata } from "next";
import { cache, Suspense } from "react";
import { Records } from "@/components/merchant/Records";
import { DataError, Empty, Figures, Loading, OpsHead, Waiting } from "@/components/ops/parts";
import { RiskTabs } from "@/components/ops/RiskTabs";
import { StatusBadge } from "@/components/StatusBadge";
import { opsQuery } from "@/lib/ops/client";
import { formatAge, formatMoney, formatTime, secondsBetween } from "@/lib/ops/format";
import { OPERATIONS, RISK_PAGE, STATUSES, type RiskReviewRow, type RiskSummary } from "@/lib/ops/risk";

export const metadata: Metadata = { title: "Fraud" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

const viewOf = async (searchParams: SearchParams) => ((await searchParams).view === "settled" ? "SETTLED" : "OPEN");
// Asked once, for the number beside the title and for the list under it.
const load = cache((view: "OPEN" | "SETTLED") => opsQuery<{ riskSummary: RiskSummary; riskReviews: RiskReviewRow[] }>(RISK_PAGE, { view }));

export default function RiskPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <OpsHead title="Fraud" waiting={<HowMany searchParams={searchParams} />}>
        Payments, transfers, top-ups and payouts that did not look right. A person decides about each one, and somebody is waiting for every
        answer.
      </OpsHead>
      <Suspense fallback={<Loading />}>
        <RiskContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function HowMany({ searchParams }: { searchParams: SearchParams }) {
  const data = await load(await viewOf(searchParams)).catch(() => null);
  // The list below says what went wrong.
  if (!data) return null;
  const { waiting, oldestWaitingAt } = data.riskSummary;
  if (waiting === 0) return <Waiting note="Every review has an answer.">None waiting</Waiting>;
  return <Waiting note={oldestWaitingAt && `The longest wait is ${formatAge(secondsBetween(oldestWaitingAt, new Date()))}.`}>{waiting} waiting</Waiting>;
}

async function RiskContent({ searchParams }: { searchParams: SearchParams }) {
  const view = await viewOf(searchParams);
  let data: Awaited<ReturnType<typeof load>>;
  try {
    data = await load(view);
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <>
      <div className="space-y-4">
        <RiskTabs active={view === "OPEN" ? "waiting" : "settled"} />
        <Reviews rows={data.riskReviews} open={view === "OPEN"} />
      </div>
      <Yesterday summary={data.riskSummary} />
    </>
  );
}

function Yesterday({ summary: { checked, held, stopped, degraded } }: { summary: RiskSummary }) {
  const count = (number: number) => number.toLocaleString("en-US");
  return (
    <div className="space-y-3">
      <h2 className="text-[1.15rem] font-semibold tracking-tight">Since this time yesterday</h2>
      <Figures
        label="Since this time yesterday"
        rows={[
          ["Checked", count(checked)],
          ["Let through", count(checked - held - stopped)],
          ["Kept waiting", count(held)],
          ["Stopped", count(stopped)],
        ]}
      />
      {degraded > 0 && (
        <p className="text-muted-foreground text-sm">
          {count(degraded)} of these were decided by amount alone, because the checks could not read what they needed in time.
        </p>
      )}
    </div>
  );
}

function Reviews({ rows, open }: { rows: RiskReviewRow[]; open: boolean }) {
  if (rows.length === 0) return <Empty>{open ? "Nothing to decide." : "Nothing has been decided yet."}</Empty>;
  const now = new Date();
  return (
      <Records
        dense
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
  );
}
