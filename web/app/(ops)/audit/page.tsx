import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DataError, Empty, JsonDetails, Loading } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { opsQuery } from "@/lib/ops/client";
import { formatTime, humanize } from "@/lib/ops/format";
import { AUDIT_PAGE, type AuditEvent } from "@/lib/ops/queries";

export const metadata: Metadata = { title: "Audit log" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function AuditPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <h1 className={styles.pageTitle}>Audit log</h1>
      <p className={styles.lead}>
        Who signed in, who was refused, and what each member of staff opened. Entries can be added but never changed or
        removed. Only administrators can read this page.
      </p>
      <Suspense fallback={<Loading />}>
        <AuditContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function AuditContent({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const one = (key: string) => (typeof params[key] === "string" ? params[key] || undefined : undefined);
  const filters = { action: one("action"), actorId: one("actor") };

  let events: AuditEvent[];
  try {
    events = (await opsQuery<{ auditEvents: AuditEvent[] }>(AUDIT_PAGE, filters)).auditEvents;
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <>
      {(filters.action || filters.actorId) && (
        <Link href="/audit" className={styles.buttonGhost}>
          Show everything
        </Link>
      )}
      {events.length === 0 ? <Empty>Nothing recorded yet.</Empty> : <AuditTable events={events} />}
    </>
  );
}

function AuditTable({ events }: { events: AuditEvent[] }) {
  return (
    <div className={styles.tableWrap}>
      <table className={styles.table}>
        <thead>
          <tr>
            <th>When</th>
            <th>What</th>
            <th>Who</th>
            <th>Target</th>
            <th>From</th>
            <th>Details</th>
          </tr>
        </thead>
        <tbody>
          {events.map((event) => (
            <tr key={event.id}>
              <td className="whitespace-nowrap">{formatTime(event.occurredAt)}</td>
              <td className="whitespace-nowrap">
                <Link href={`/audit?action=${encodeURIComponent(event.action)}`}>{humanize(event.action.replaceAll(".", " "))}</Link>
              </td>
              <td>
                {typeof event.details?.actor_name === "string" ? event.details.actor_name : humanize(event.actorType)}
                {event.actorId && (
                  <div className={styles.mono}>
                    <Link href={`/audit?actor=${encodeURIComponent(event.actorId)}`}>{event.actorId}</Link>
                  </div>
                )}
              </td>
              <td className={styles.mono}>{event.target}</td>
              <td className={styles.mono}>{event.ip}</td>
              <td className="whitespace-nowrap">{event.details && Object.keys(event.details).length > 0 && <JsonDetails value={event.details} />}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
