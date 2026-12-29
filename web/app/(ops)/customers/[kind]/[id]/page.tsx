import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { opsQuery } from "@/lib/ops/client";
import { customerPath, describeEvent, eventLink, isCustomerKind, TIMELINE_GROUPS, type CustomerKind } from "@/lib/ops/customers";
import { formatMoney, formatTime, isUuid } from "@/lib/ops/format";
import { CUSTOMER_TIMELINE, type TimelineData, type TimelineEvent } from "@/lib/ops/queries";

type Props = { params: Promise<{ kind: string; id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> };

export default function CustomerPage(props: Props) {
  return (
    <Suspense fallback={<Loading />}>
      <Timeline {...props} />
    </Suspense>
  );
}

async function Timeline({ params, searchParams }: Props) {
  const [{ kind, id }, query] = await Promise.all([params, searchParams]);
  if (!isCustomerKind(kind) || !isUuid(id)) notFound();
  const tabs = TIMELINE_GROUPS.filter((tab) => !("only" in tab) || tab.only === kind);
  const group = tabs.find((tab) => tab.group?.toLowerCase() === query.show)?.group ?? null;
  const cursor = typeof query.before === "string" ? query.before : null;
  const href = (show: string | null, before?: string) => {
    const search = new URLSearchParams({ ...(show && { show: show.toLowerCase() }), ...(before && { before }) }).toString();
    return customerPath(kind, id) + (search && `?${search}`);
  };

  let timeline: TimelineData["customerTimeline"];
  try {
    timeline = (await opsQuery<TimelineData>(CUSTOMER_TIMELINE, { kind: kind.toUpperCase(), id, group, cursor })).customerTimeline;
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <section aria-labelledby="timeline" className="space-y-5">
      <h2 id="timeline" className={styles.sectionTitle}>
        What happened
      </h2>
      <nav aria-label="Show" className="-mx-1 overflow-x-auto px-1">
        <div className={styles.tabs}>
          {tabs.map((tab) => (
            <Link key={tab.label} href={href(tab.group)} scroll={false} aria-current={tab.group === group ? "true" : undefined} className={tab.group === group ? styles.tabActive : styles.tab}>
              {tab.label}
            </Link>
          ))}
        </div>
      </nav>
      {timeline.events.length === 0 ? <Empty>{group ? "Nothing like that has happened." : "Nothing has happened yet."}</Empty> : <Events events={timeline.events} kind={kind} />}
      {(cursor || timeline.nextCursor) && (
        <p className="flex flex-wrap justify-between gap-2">
          {cursor && (
            <Link href={href(group)} scroll={false} className={styles.buttonGhost}>
              Back to the newest
            </Link>
          )}
          {timeline.nextCursor && (
            <Link href={href(group, timeline.nextCursor)} scroll={false} className={`${styles.buttonGhost} ml-auto`}>
              Show older
            </Link>
          )}
        </p>
      )}
    </section>
  );
}

const monthOf = (event: TimelineEvent) => new Date(event.at).toLocaleDateString("en-US", { month: "long", year: "numeric", timeZone: "UTC" });

function Events({ events, kind }: { events: TimelineEvent[]; kind: CustomerKind }) {
  const months = Map.groupBy(events, monthOf);
  return [...months].map(([month, inMonth]) => (
    <div key={month} className="space-y-2">
      <h3 className="text-muted-foreground text-sm font-medium">{month}</h3>
      <ol className="bg-card border-border/70 divide-y rounded-3xl border">
        {inMonth.map((event) => (
          <Event key={event.type + event.id} event={event} kind={kind} />
        ))}
      </ol>
    </div>
  ));
}

function Event({ event, kind }: { event: TimelineEvent; kind: CustomerKind }) {
  const words = describeEvent(event, kind);
  const follow = eventLink(event);
  const person = event.personId && { href: customerPath("buyer", event.personId), label: event.type.startsWith("transfer") ? "Open the other person" : "Open the buyer" };
  const shop = kind === "buyer" && event.merchantId && { href: customerPath("merchant", event.merchantId), label: "Open the shop" };
  const links = [follow, person, shop].filter((link) => !!link);
  return (
    <li className="flex flex-wrap items-start justify-between gap-x-6 gap-y-1 px-5 py-3 text-sm md:px-6">
      <div className="min-w-0 flex-1 basis-56 space-y-0.5">
        <p className="flex flex-wrap items-center gap-x-2.5 gap-y-1">
          <span className="font-medium break-words">{words.title}</span>
          {words.status && <StatusBadge status={words.status.code} label={words.status.label} />}
        </p>
        {words.detail && <p className="text-muted-foreground break-words">{words.detail}</p>}
        {event.note && <p className="break-words whitespace-pre-line">{event.note}</p>}
        <p className="text-muted-foreground flex flex-wrap items-center gap-x-4 gap-y-1 text-xs">
          <span>
            {formatTime(event.at)}
            {event.actorName && `, by ${event.actorName}`}
          </span>
          {links.map((link) => (
            <Link key={link.href} href={link.href} className="hover:text-foreground py-1 underline underline-offset-4">
              {link.label}
            </Link>
          ))}
        </p>
      </div>
      {event.amountMinor && (
        <p className="tabular shrink-0 font-semibold">
          {words.sign}
          {formatMoney(event.amountMinor, event.currency)}
        </p>
      )}
    </li>
  );
}
