import type { Metadata } from "next";
import { connection } from "next/server";
import { Suspense } from "react";
import { Band, PAGE } from "@/components/site/Band";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { OpenIncident, PastIncidents, seconds } from "@/components/status/Incidents";
import { Parts } from "@/components/status/Parts";
import { Refresh } from "@/components/status/Refresh";
import { Time } from "@/components/Time";
import { Skeleton } from "@/components/ui/skeleton";
import { cn } from "@/lib/utils";
import { headline, type Status, verdict } from "@/lib/status";
import { readStatus } from "@/lib/statusServer";

export const metadata: Metadata = {
  title: "Status",
  description: "How each part of jwallet is doing now, how it did in the last 90 days, and what happened when it was not fine.",
  alternates: { types: { "application/atom+xml": "/status/feed.xml" } },
};

export default function StatusPage() {
  return (
    <div className="flex min-h-dvh flex-col">
      <PublicHeader over="band" />
      <main className="flex-1 pb-20 md:pb-28">
        <Suspense fallback={<Waiting />}>
          <Now />
        </Suspense>
      </main>
      <PublicFooter />
    </div>
  );
}

async function Now() {
  await connection();
  const { status, now } = await readStatus();
  const planned = status?.open.filter((one) => one.kind === "MAINTENANCE") ?? [];
  const going = status?.open.filter((one) => one.kind === "INCIDENT") ?? [];
  return (
    <>
      <Refresh seconds={60} />
      <Verdict status={status} now={now} />
      {status?.components && (
        <div className={cn(PAGE, "space-y-16 pt-12 md:space-y-20 md:pt-16")}>
          {going.length > 0 && (
            <Section title="Happening now">
              {going.map((one) => (
                <OpenIncident key={one.id} incident={one} />
              ))}
            </Section>
          )}
          {planned.length > 0 && (
            <Section title="Planned work">
              {planned.map((one) => (
                <OpenIncident key={one.id} incident={one} />
              ))}
            </Section>
          )}
          <Section title="Every part of jwallet">
            <Parts parts={status.components} now={now} known={verdict(status, now) !== "unknown"} />
            <p className="text-muted-foreground max-w-prose text-sm text-pretty">
              We check every minute. Up means it answered, even if it was slow. Days are counted in UTC, and time we did not measure is left out and drawn as an empty bar.
            </p>
          </Section>
          <Section title="Past incidents">{status.past.length > 0 ? <PastIncidents incidents={status.past} /> : <p className="text-muted-foreground">Nothing in the last 90 days.</p>}</Section>
        </div>
      )}
    </>
  );
}

function Verdict({ status, now }: { status: Status | null; now: number }) {
  const unknown = verdict(status, now) === "unknown";
  return (
    <Band>
      <section aria-live="polite">
        <h1 className="font-display text-[2.4rem] leading-[1.06] text-balance break-words md:text-[4rem]">{headline(status, now)}</h1>
        <p className="text-vault-muted mt-5 max-w-lg text-pretty">
          {unknown && "Our checks have not reported in, so we would rather not guess. What you see below is the last we knew. "}
          {status?.checked_at && (
            <>
              Last checked <Time at={seconds(status.checked_at)} />.{" "}
            </>
          )}
          <a href="/status/feed.xml" className="text-vault-foreground underline underline-offset-4">
            Follow in a news reader
          </a>
        </p>
      </section>
    </Band>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="space-y-6">
      <h2 className="font-display text-[1.75rem] leading-tight md:text-[2.15rem]">{title}</h2>
      {children}
    </section>
  );
}

function Waiting() {
  return (
    <div aria-busy="true" aria-label="Loading">
      <Band>
        <h1 className="sr-only">Status</h1>
        <Skeleton className="h-36 max-w-2xl" />
      </Band>
      <div className={cn(PAGE, "pt-16")}>
        <Skeleton className="h-96 rounded-3xl" />
      </div>
    </div>
  );
}
