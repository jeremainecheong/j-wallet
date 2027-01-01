import type { Metadata } from "next";
import Link from "next/link";
import { cache } from "react";
import { DataError, Empty, Loaded, OpsHead, Waiting } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { Tabs } from "@/components/shell/Tabs";
import { Refresh } from "@/components/status/Refresh";
import { Time } from "@/components/Time";
import { type HelpState, topicLabel } from "@/lib/help/topics";
import { opsRest } from "@/lib/ops/client";
import { formatAge, isUuid, secondsBetween } from "@/lib/ops/format";
import { type Inbox, VIEWS, viewOf } from "@/lib/ops/help";

export const metadata: Metadata = { title: "Questions" };

type Props = { searchParams: Promise<{ view?: string; after?: string }> };

// Asked once, for the number beside the title and for the list under it.
const load = cache((state: HelpState, after?: string) => opsRest<Inbox>(`/ops/help?state=${state}${after && isUuid(after) ? `&cursor=${after}` : ""}`));

export default function HelpDeskPage({ searchParams }: Props) {
  return (
    <>
      <OpsHead title="Questions" waiting={<HowMany searchParams={searchParams} />}>
        What people ask in the help centre. Whoever has waited longest comes first, and your answer reaches them by email.
      </OpsHead>
      <Loaded>
        <Questions searchParams={searchParams} />
      </Loaded>
    </>
  );
}

const waited = (since: string) => formatAge(secondsBetween(since, new Date()));

async function HowMany({ searchParams }: Props) {
  const { view, after } = await searchParams;
  const { state } = viewOf(view);
  const inbox = await load(state, after).catch(() => null);
  // The list below says what went wrong.
  if (!inbox) return null;
  const longest = state === "OPEN" && !after ? inbox.requests[0] : undefined;
  return <Waiting note={longest && `The longest wait is ${waited(longest.since)}.`}>{inbox.open_count || "None"} waiting</Waiting>;
}

async function Questions({ searchParams }: Props) {
  const { view: asked, after } = await searchParams;
  const view = viewOf(asked);
  let inbox: Inbox;
  try {
    inbox = await load(view.state, after);
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <div className="space-y-4">
      <Refresh seconds={60} />
      <Tabs
        label="Which questions"
        items={VIEWS.map((one) => ({ label: one.label, href: `/help-desk?view=${one.state}`, on: one.state === view.state, count: one.state === "OPEN" ? inbox.open_count : undefined }))}
      />
      {inbox.requests.length === 0 ? (
        <Empty>{view.empty}</Empty>
      ) : (
        <ul className="divide-y border-y text-sm">
          {inbox.requests.map((one) => (
            <li key={one.id}>
              <Link
                href={`/help-desk/${one.id}`}
                className="group hover:bg-accent/40 focus-visible:ring-ring/60 grid grid-cols-[minmax(0,1fr)_auto] items-baseline gap-x-6 gap-y-1 px-0.5 py-3 transition-colors outline-none focus-visible:ring-[3px] focus-visible:ring-inset md:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)_12rem]"
              >
                <span className="truncate font-medium underline-offset-4 group-hover:underline">{one.name || one.email}</span>
                <span className="text-muted-foreground truncate max-md:order-last max-md:col-span-2">
                  {topicLabel(one.topic)}, {one.reference}
                </span>
                <span className="text-muted-foreground tabular text-right">{view.state === "OPEN" ? `Waiting ${waited(one.since)}` : <Time at={Date.parse(one.since) / 1000} />}</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
      {inbox.next && (
        <Link href={`/help-desk?view=${view.state}&after=${inbox.next}`} className={styles.buttonGhost}>
          Next page
        </Link>
      )}
    </div>
  );
}
