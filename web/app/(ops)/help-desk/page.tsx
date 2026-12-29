import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { Refresh } from "@/components/status/Refresh";
import { Time } from "@/components/Time";
import { topicLabel } from "@/lib/help/topics";
import { opsRest } from "@/lib/ops/client";
import { isUuid } from "@/lib/ops/format";
import { type Inbox, VIEWS, viewOf } from "@/lib/ops/help";

export const metadata: Metadata = { title: "Questions" };

type Props = { searchParams: Promise<{ view?: string; after?: string }> };

export default function HelpDeskPage({ searchParams }: Props) {
  return (
    <>
      <h1 className={styles.pageTitle}>Questions</h1>
      <p className={styles.lead}>What people ask in the help centre. Whoever has waited longest comes first, and your answer reaches them by email.</p>
      <Suspense fallback={<Loading />}>
        <Questions searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function Questions({ searchParams }: Props) {
  const { view: asked, after } = await searchParams;
  const view = viewOf(asked);
  let inbox: Inbox;
  try {
    inbox = await opsRest<Inbox>(`/ops/help?state=${view.state}${after && isUuid(after) ? `&cursor=${after}` : ""}`);
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <>
      <Refresh seconds={60} />
      <nav className={`${styles.tabs} max-w-full overflow-x-auto`} aria-label="Which questions">
        {VIEWS.map((one) => (
          <Link key={one.state} href={`/help-desk?view=${one.state}`} aria-current={one.state === view.state ? "page" : undefined} className={`${one.state === view.state ? styles.tabActive : styles.tab} whitespace-nowrap`}>
            {one.label}
            {one.state === "OPEN" && inbox.open_count > 0 && <span className="tabular ml-2 opacity-70">{inbox.open_count}</span>}
          </Link>
        ))}
      </nav>
      {inbox.requests.length === 0 ? (
        <Empty>{view.empty}</Empty>
      ) : (
        <ul className={`${styles.section} space-y-0! divide-y py-2!`}>
          {inbox.requests.map((one) => (
            <li key={one.id}>
              <Link href={`/help-desk/${one.id}`} className="group flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 py-4">
                <span className="min-w-0">
                  <span className="block font-medium break-words underline-offset-4 group-hover:underline">{one.name || one.email}</span>
                  <span className="text-muted-foreground block text-sm">
                    {topicLabel(one.topic)}, {one.reference}
                  </span>
                </span>
                <span className="text-muted-foreground text-sm">
                  {view.state === "OPEN" ? "Waiting since " : ""}
                  <Time at={Date.parse(one.since) / 1000} />
                </span>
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
    </>
  );
}
