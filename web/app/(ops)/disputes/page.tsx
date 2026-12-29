import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Records } from "@/components/merchant/Records";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { StatusBadge } from "@/components/StatusBadge";
import { Card } from "@/components/ui/card";
import { disputeReason, disputeStatus } from "@/lib/merchant/words";
import { opsQuery } from "@/lib/ops/client";
import { formatAge, formatMoney, formatTime, secondsBetween } from "@/lib/ops/format";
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
        Payments a buyer asked their bank to take back, soonest deadline first. The shop answers from its own dashboard, so this
        page is for following along and helping them.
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

function deadline(dispute: DisputeSummary, now: Date): { label: string; urgent: boolean } {
  if (!dispute.open) return { label: `Closed ${formatTime(dispute.closedAt)}`, urgent: false };
  if (dispute.status.endsWith("UNDER_REVIEW")) return { label: "Answer sent", urgent: false };
  if (!dispute.evidenceDueBy) return { label: "No deadline", urgent: false };
  const left = -secondsBetween(dispute.evidenceDueBy, now);
  if (left <= 0) return { label: `Overdue by ${formatAge(-left)}`, urgent: true };
  return { label: `Due in ${formatAge(left)}`, urgent: left < 2 * 86_400 };
}

function DisputesTable({ disputes }: { disputes: DisputeSummary[] }) {
  if (disputes.length === 0) return <Empty>No disputes in this view.</Empty>;
  const now = new Date();
  return (
    <Card className="py-0">
      <Records
        what="Shop"
        whenLabel="Answer due"
        rows={disputes.map((d) => {
          const due = deadline(d, now);
          return {
            id: d.id,
            href: `/disputes/${d.id}`,
            name: d.merchantName ?? "Shop not found yet",
            note: disputeReason(d.reason ?? "general"),
            status: <StatusBadge status={d.status} label={disputeStatus(d.disposition ?? d.status, "staff")} />,
            when: due.urgent ? <strong className="text-foreground">{due.label}</strong> : due.label,
            amount: formatMoney(d.amountMinor, d.currency),
          };
        })}
      />
    </Card>
  );
}
