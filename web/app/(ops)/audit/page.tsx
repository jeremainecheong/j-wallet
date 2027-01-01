import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DataError, Empty, JsonDetails, Loading, OpsHead } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { opsQuery } from "@/lib/ops/client";
import { pathOfTarget } from "@/lib/ops/customers";
import { formatTime, humanize } from "@/lib/ops/format";
import { AUDIT_PAGE, type AuditEvent } from "@/lib/ops/queries";

export const metadata: Metadata = { title: "Audit log" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function AuditPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <OpsHead title="Audit log">
        Who signed in, who was refused, which customers each member of staff opened, and what they stopped or allowed. Entries can be added but never changed or
        removed. Only administrators can read this page.
      </OpsHead>
      <Suspense fallback={<Loading />}>
        <AuditContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function AuditContent({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const one = (key: string) => (typeof params[key] === "string" ? params[key] || undefined : undefined);
  const filters = { action: one("action"), actorId: one("actor"), pageViews: one("views") === "1" };

  let events: AuditEvent[];
  try {
    events = (await opsQuery<{ auditEvents: AuditEvent[] }>(AUDIT_PAGE, filters)).auditEvents;
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <div className="space-y-4">
      <div className="-mx-4 flex flex-wrap gap-2">
        {(filters.action || filters.actorId) && (
          <Link href="/audit" className={styles.buttonGhost}>
            Show everyone and everything
          </Link>
        )}
        {!filters.action && (
          <Link href={pagesLink(filters)} className={styles.buttonGhost}>
            {filters.pageViews ? "Hide what staff looked at" : "Also show what staff looked at"}
          </Link>
        )}
      </div>
      {events.length === 0 ? <Empty>Nothing recorded yet.</Empty> : <AuditTable events={events} />}
    </div>
  );
}

function pagesLink({ actorId, pageViews }: { actorId?: string; pageViews: boolean }): string {
  const query = new URLSearchParams({ ...(actorId && { actor: actorId }), ...(!pageViews && { views: "1" }) }).toString();
  return query ? `/audit?${query}` : "/audit";
}

function Target({ target }: { target: string }) {
  const path = pathOfTarget(target);
  const className = "text-muted-foreground font-mono text-xs break-all";
  return <> {path ? <Link href={path} className={`${className} underline underline-offset-4`}>{target}</Link> : <span className={className}>{target}</span>}</>;
}

function who(event: AuditEvent): string {
  if (event.actorName) return event.actorName;
  return typeof event.details?.actor_name === "string" ? event.details.actor_name : humanize(event.actorType);
}

// One entry a row: what happened and to what, then who, when and from where.
function AuditTable({ events }: { events: AuditEvent[] }) {
  return (
    <ul className="divide-y border-y text-sm">
      {events.map((event) => (
        <li key={event.id} className="grid items-baseline gap-x-6 gap-y-1 px-0.5 py-3 md:grid-cols-[minmax(0,1fr)_auto_4.5rem]">
          <p className="min-w-0 break-words">
            <Link href={`/audit?action=${encodeURIComponent(event.action)}`} className="font-medium underline-offset-4 hover:underline">
              {humanize(event.action.replaceAll(".", " "))}
            </Link>
            {event.target && <Target target={event.target} />}
          </p>
          <p className="text-muted-foreground tabular md:text-right">
            {event.actorId ? (
              <Link href={`/audit?actor=${encodeURIComponent(event.actorId)}`} className="text-foreground underline underline-offset-4">
                {who(event)}
              </Link>
            ) : (
              who(event)
            )}
            , {formatTime(event.occurredAt)}
            {event.ip && `, from ${event.ip}`}
          </p>
          {event.details && Object.keys(event.details).length > 0 && <JsonDetails value={event.details} className="whitespace-nowrap open:md:col-span-3" />}
        </li>
      ))}
    </ul>
  );
}
