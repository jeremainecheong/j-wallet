import type { Metadata } from "next";
import { connection } from "next/server";
import { CheckCircle2 } from "@/components/icons";
import { Soon } from "@/components/shell/Soon";
import { PAGE } from "@/components/site/page";
import { PublicPage } from "@/components/site/PublicPage";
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
    <PublicPage>
      <div className={cn(PAGE, "pt-4 md:pt-8")}>
        <Soon fallback={<Waiting />}>
          <Now />
        </Soon>
      </div>
    </PublicPage>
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
        <div className="space-y-16 pt-14 md:space-y-24 md:pt-20">
          {going.length > 0 && (
            <Section title="Happening now">
              {going.map((one) => (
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
          {planned.length > 0 && (
            <Section title="Planned work">
              {planned.map((one) => (
                <OpenIncident key={one.id} incident={one} />
              ))}
            </Section>
          )}
          <Section title="Past incidents">{status.past.length > 0 ? <PastIncidents incidents={status.past} /> : <p className="text-muted-foreground text-lg">Nothing in the last 90 days.</p>}</Section>
        </div>
      )}
    </>
  );
}

// How things are, as large as the page allows. The words always say it too, so nothing hangs on the colour.
const LOOK = {
  fine: "bg-vault",
  maintenance: "bg-[#f7e8ae] text-[#161a17]",
  slow: "bg-[#f7e8ae] text-[#161a17]",
  unknown: "bg-[#f7e8ae] text-[#161a17]",
  down: "bg-card border-destructive border-2",
};

function Verdict({ status, now }: { status: Status | null; now: number }) {
  const state = verdict(status, now);
  return (
    <section aria-live="polite" className={cn("rise-in rounded-[1.75rem] px-6 pt-8 pb-8 md:px-14 md:pt-16 md:pb-14", LOOK[state])}>
      {state === "fine" && <CheckCircle2 className="text-success mb-6 size-12 md:mb-9 md:size-16" aria-hidden />}
      {state === "down" && <p className="text-destructive mb-5 text-lg font-semibold">Not working</p>}
      <h1 className="font-display max-w-[15ch] text-[2.75rem] leading-[0.92] text-balance break-words md:text-[4.5rem]">{headline(status, now)}</h1>
      <p className="mt-6 max-w-lg text-pretty md:mt-8">
        {state === "unknown" && "Our checks have not reported in, so we would rather not guess. What you see below is the last we knew. "}
        {status?.checked_at && (
          <>
            Last checked <Time at={seconds(status.checked_at)} />.{" "}
          </>
        )}
        <a href="/status/feed.xml" className="underline underline-offset-4">
          Follow in a news reader
        </a>
      </p>
    </section>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="space-y-6">
      <h2 className="font-display text-[2rem] leading-[1.02] md:text-[2.5rem]">{title}</h2>
      {children}
    </section>
  );
}

function Waiting() {
  return (
    <div aria-busy="true" aria-label="Loading">
      <h1 className="sr-only">Status</h1>
      <Skeleton className="h-80 rounded-[1.75rem] md:h-[27rem]" />
      <Skeleton className="mt-20 h-96 rounded-[1.75rem]" />
    </div>
  );
}
