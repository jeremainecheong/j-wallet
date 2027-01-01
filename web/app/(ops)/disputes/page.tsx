import type { Metadata } from "next";
import { cache } from "react";
import { Records } from "@/components/merchant/Records";
import { DataError, Empty, Loaded, OpsHead, Waiting } from "@/components/ops/parts";
import { Tabs } from "@/components/shell/Tabs";
import { StatusBadge } from "@/components/StatusBadge";
import { disputeReason, disputeStatus } from "@/lib/merchant/words";
import { opsQuery } from "@/lib/ops/client";
import { formatAge, formatMoney, formatTime, secondsBetween } from "@/lib/ops/format";
import { DISPUTES_PAGE, type DisputeSummary } from "@/lib/ops/queries";

export const metadata: Metadata = { title: "Disputes" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

const VIEWS = {
  open: { label: "Open", variables: { openOnly: true } },
  closed: { label: "Closed", variables: { statuses: ["WON", "LOST", "WARNING_CLOSED"] } },
  all: { label: "All", variables: {} },
} as const;
type View = keyof typeof VIEWS;

// Asked once, for the number beside the title and for the list under it.
const load = cache((view: View) => opsQuery<{ disputes: DisputeSummary[] }>(DISPUTES_PAGE, VIEWS[view].variables));

export default function DisputesPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <OpsHead title="Disputes" waiting={<HowMany />}>
        Payments a buyer asked their bank to take back, soonest deadline first. The shop answers from its own dashboard, so this
        page is for following along and helping them.
      </OpsHead>
      <Loaded>
        <DisputesContent searchParams={searchParams} />
      </Loaded>
    </>
  );
}

// Those whose shop still has to answer. The bank has the rest.
async function HowMany() {
  const open = await load("open").catch(() => null);
  // The list below says what went wrong.
  if (!open) return null;
  const now = new Date();
  const waiting = open.disputes.filter((dispute) => dispute.open && !dispute.status.endsWith("UNDER_REVIEW"));
  const next = waiting.filter((dispute) => dispute.evidenceDueBy).sort((a, b) => a.evidenceDueBy!.localeCompare(b.evidenceDueBy!))[0];
  const due = next && deadline(next, now);
  return (
    <Waiting bad={due?.urgent} note={due ? `The next answer: ${due.label.charAt(0).toLowerCase()}${due.label.slice(1)}.` : "No shop has to answer now."}>
      {waiting.length || "None"} waiting
    </Waiting>
  );
}

async function DisputesContent({ searchParams }: { searchParams: SearchParams }) {
  const raw = (await searchParams).view;
  const view: View = typeof raw === "string" && raw in VIEWS ? (raw as View) : "open";

  let disputes: DisputeSummary[];
  try {
    disputes = (await load(view)).disputes;
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <div className="space-y-4">
      <Tabs label="Dispute views" items={(Object.keys(VIEWS) as View[]).map((key) => ({ label: VIEWS[key].label, href: `/disputes?view=${key}`, on: key === view }))} />
      <DisputesTable disputes={disputes} />
    </div>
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
      <Records
        dense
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
  );
}
