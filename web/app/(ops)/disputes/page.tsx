import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DataError, Empty, Loading, StatusPill } from "@/components/ops/parts";
import { opsQuery } from "@/lib/ops/client";
import { formatAge, formatMoney, formatTime, humanize, secondsBetween } from "@/lib/ops/format";
import { DISPUTES_PAGE, type DisputeSummary } from "@/lib/ops/queries";
import { ui as styles } from "@/components/ops/ui";

export const metadata: Metadata = { title: "Disputes" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

const VIEWS = {
  open: { label: "Open", variables: { openOnly: true } },
  closed: { label: "Closed", variables: { statuses: ["WON", "LOST", "WARNING_CLOSED"] } },
  all: { label: "All", variables: {} },
} as const;
type View = keyof typeof VIEWS;

export default function DisputesPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <h1 className={styles.pageTitle}>Disputes</h1>
      <p className={styles.lead}>
        Chargebacks as the dispute workflow records them. Open disputes are listed by evidence deadline. Submitting
        evidence or accepting happens in the dispute workflow, not here.
      </p>
      <Suspense fallback={<Loading />}>
        <DisputesContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function DisputesContent({ searchParams }: { searchParams: SearchParams }) {
  const raw = (await searchParams).view;
  const view: View = typeof raw === "string" && raw in VIEWS ? (raw as View) : "open";

  let disputes: DisputeSummary[];
  try {
    disputes = (await opsQuery<{ disputes: DisputeSummary[] }>(DISPUTES_PAGE, VIEWS[view].variables)).disputes;
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <>
      <nav className={styles.tabs} aria-label="Dispute views">
        {(Object.keys(VIEWS) as View[]).map((key) => (
          <Link key={key} href={`/disputes?view=${key}`} className={key === view ? styles.tabActive : styles.tab}
            aria-current={key === view ? "page" : undefined}>
            {VIEWS[key].label}
          </Link>
        ))}
      </nav>
      <DisputesTable disputes={disputes} />
    </>
  );
}

function Deadline({ dispute, now }: { dispute: DisputeSummary; now: Date }) {
  if (!dispute.open) return <span className={styles.muted}>Closed {formatTime(dispute.closedAt)}</span>;
  if (!dispute.evidenceDueBy) return <span className={styles.muted}>—</span>;
  const left = -secondsBetween(dispute.evidenceDueBy, now);
  if (left <= 0) return <strong>Overdue by {formatAge(-left)}</strong>;
  const urgent = left < 2 * 86_400;
  return (
    <span title={formatTime(dispute.evidenceDueBy)}>
      {urgent ? <strong>in {formatAge(left)}</strong> : `in ${formatAge(left)}`}
    </span>
  );
}

function DisputesTable({ disputes }: { disputes: DisputeSummary[] }) {
  if (disputes.length === 0) return <Empty>No disputes in this view.</Empty>;
  const now = new Date();
  return (
    <div className={styles.tableWrap}>
      <table className={styles.table}>
        <thead>
          <tr>
            <th>Dispute</th>
            <th>Status</th>
            <th className={styles.num}>Amount</th>
            <th>Reason</th>
            <th>Evidence due</th>
            <th>Merchant</th>
            <th>Opened</th>
          </tr>
        </thead>
        <tbody>
          {disputes.map((d) => (
            <tr key={d.id}>
              <td>
                <Link href={`/disputes/${d.id}`} className={styles.mono}>
                  {d.stripeDisputeId}
                </Link>
              </td>
              <td>
                <StatusPill status={d.status} />
                {d.disposition && d.disposition !== d.status && (
                  <div className={styles.muted}>{humanize(d.disposition)}</div>
                )}
              </td>
              <td className={styles.num}>{formatMoney(d.amountMinor, d.currency)}</td>
              <td>{humanize(d.reason)}</td>
              <td>
                <Deadline dispute={d} now={now} />
              </td>
              <td className={styles.mono}>{d.merchantId ?? <span className={styles.muted}>unmatched</span>}</td>
              <td className={styles.muted}>{formatTime(d.openedAt)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
