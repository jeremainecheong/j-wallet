import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { AnnounceButton, UpdateForm } from "@/components/ops/IncidentDesk";
import { ui as styles } from "@/components/ops/ui";
import { OpenIncident, PastIncidents, seconds } from "@/components/status/Incidents";
import { LevelBadge } from "@/components/status/Parts";
import { Refresh } from "@/components/status/Refresh";
import { Time } from "@/components/Time";
import { opsQuery } from "@/lib/ops/client";
import { STATUS_CHECKS, type StatusCheck } from "@/lib/ops/queries";
import { headline, LEVELS, type Level, partName, PARTS } from "@/lib/status";
import { readStatus } from "@/lib/statusServer";

export const metadata: Metadata = { title: "Status page" };

export default function IncidentsPage() {
  return (
    <>
      <h1 className={styles.pageTitle}>Status page</h1>
      <p className={styles.lead}>
        What everyone sees at{" "}
        <Link href="/status" className="text-foreground underline underline-offset-4">
          /status
        </Link>
        . The checks open and close incidents by themselves. Once you write in one, only people can change it, so remember to close it.
      </p>
      <Suspense fallback={<Loading />}>
        <Desk />
      </Suspense>
    </>
  );
}

async function Desk() {
  let checks: StatusCheck[];
  try {
    checks = (await opsQuery<{ statusChecks: StatusCheck[] }>(STATUS_CHECKS)).statusChecks;
  } catch (error) {
    return <DataError error={error} />;
  }
  const { status, now } = await readStatus();
  return (
    <>
      <Refresh seconds={60} />
      <section aria-label="What the page says" className="bg-vault ring-foil flex flex-wrap items-end justify-between gap-6 rounded-[2rem] p-6 md:p-8">
        <div>
          <p className="text-vault-muted text-sm">The page says</p>
          <p className="font-display mt-1 text-[2rem] leading-tight text-balance md:text-[2.6rem]">{headline(status, now)}</p>
          {status?.checked_at && (
            <p className="text-vault-muted mt-2 text-sm">
              Last checked <Time at={seconds(status.checked_at)} />
            </p>
          )}
        </div>
        <AnnounceButton />
      </section>

      {!!status?.open?.length && <h2 className="sr-only">Now and planned</h2>}
      {status?.open?.map((incident) => (
        <OpenIncident key={incident.id} incident={incident}>
          <UpdateForm incident={{ id: incident.id, kind: incident.kind, stage: incident.stage }} />
        </OpenIncident>
      ))}

      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>What the last check found</h2>
        {checks.length === 0 ? <Empty>No check has run yet.</Empty> : <Checks checks={checks} />}
      </section>

      {!!status?.past?.length && (
        <section className={styles.section}>
          <h2 className={styles.sectionTitle}>Past incidents</h2>
          <PastIncidents incidents={status.past} />
        </section>
      )}
    </>
  );
}

const ORDER = Object.keys(PARTS);

function Checks({ checks }: { checks: StatusCheck[] }) {
  const rows = [...checks].sort((a, b) => ORDER.indexOf(a.name) - ORDER.indexOf(b.name));
  return (
    <ul className="divide-y">
      {rows.map((check) => (
        <li key={check.name} className="flex flex-wrap items-start justify-between gap-x-6 gap-y-1 py-3 text-sm">
          <div className="min-w-0">
            <p className="font-medium">{partName(check.name)}</p>
            <p className="text-muted-foreground break-words">
              {check.causes.length ? `${check.causes.join("; ")}.` : "Nothing wrong."}
              {check.reading !== check.level && ` The page still says "${LEVELS[check.level as Level]}" until a few more checks agree.`}
            </p>
          </div>
          <LevelBadge level={check.reading as Level} />
        </li>
      ))}
    </ul>
  );
}
