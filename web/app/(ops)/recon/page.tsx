import type { Metadata } from "next";
import Form from "next/form";
import Link from "next/link";
import { cache } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ChevronRight } from "@/components/icons";
import { DataError, Empty, JsonDetails, Loaded, OpsHead, Pill, StatusPill, Waiting } from "@/components/ops/parts";
import { ScrollBox } from "@/components/ui/scroll-box";
import { opsQuery } from "@/lib/ops/client";
import { AGE_BUCKET_LABELS, formatAge, formatMoney, formatTime, humanize, isUuid, secondsBetween } from "@/lib/ops/format";
import { RECON_PAGE, type ReconException, type ReconPageData, type ReconRun, type ReconStatus } from "@/lib/ops/queries";
import { ui as styles } from "@/components/ops/ui";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Reconciliation" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

const KINDS = ["missing_internal", "missing_external", "mismatch", "drift"];
const STATUSES: ReconStatus[] = ["OPEN", "RESOLVED", "ALL"];

function param(params: Record<string, string | string[] | undefined>, key: string): string | undefined {
  const value = params[key];
  const text = (Array.isArray(value) ? value[0] : value)?.trim();
  return text ? text : undefined;
}

// Asked once, for the amount beside the title and for everything under it. The
// filters come as text, because that is what makes two questions the same one.
const load = cache((query: string) => opsQuery<ReconPageData>(RECON_PAGE, JSON.parse(query)));

async function filtersOf(searchParams: SearchParams) {
  const params = await searchParams;
  const status = param(params, "status")?.toUpperCase();
  return {
    status: STATUSES.includes(status as ReconStatus) ? (status as ReconStatus) : "OPEN",
    kind: param(params, "kind"),
    owner: param(params, "owner"),
    currency: param(params, "currency")?.toUpperCase(),
  };
}

export default function ReconciliationPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <OpsHead title="Reconciliation" waiting={<Unexplained searchParams={searchParams} />}>
        Our ledger against Stripe&apos;s balance transactions. Recon never moves money: an exception stays open until someone
        explains it.
      </OpsHead>
      <Loaded>
        <ReconContent searchParams={searchParams} />
      </Loaded>
    </>
  );
}

async function ReconContent({ searchParams }: { searchParams: SearchParams }) {
  const filters = await filtersOf(searchParams);
  let data: ReconPageData;
  try {
    data = await load(JSON.stringify(filters));
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <>
      <Summary data={data} />
      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Exceptions</h2>
        <Filters key={JSON.stringify(filters)} {...filters} />
        <Exceptions rows={data.reconExceptions} />
      </section>
      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Recent runs</h2>
        <RunsTable runs={data.reconRuns} />
      </section>
    </>
  );
}

const BUCKETS = Object.keys(AGE_BUCKET_LABELS);
// The older the exception, the darker its part of the bar.
const BUCKET_TONE: Record<string, string> = { lt_1d: "bg-destructive/25", d1_3: "bg-destructive/45", d3_7: "bg-destructive/70", gt_7d: "bg-destructive" };

const openOf = ({ byKind }: ReconPageData["reconSummary"]) => byKind.reduce((sum, row) => sum + row.count, 0);

// What nobody has explained yet. Nothing where everything adds up: the page says that itself.
async function Unexplained({ searchParams }: { searchParams: SearchParams }) {
  const data = await load(JSON.stringify(await filtersOf(searchParams))).catch(() => null);
  const open = data ? openOf(data.reconSummary) : 0;
  if (!data || open === 0) return null;
  const { byKind, oldestOpenedAt } = data.reconSummary;
  const value = new Map<string, bigint>();
  for (const row of byKind) {
    // A balance that drifted has no amount to add up. It still counts as open.
    if (row.currency) value.set(row.currency, (value.get(row.currency) ?? BigInt(0)) + BigInt(row.valueMinor));
  }
  return (
    <Waiting
      bad
      note={
        <>
          Unexplained. <span className="text-foreground font-medium">{open} open</span>
          {oldestOpenedAt && <>, the oldest for {formatAge(secondsBetween(oldestOpenedAt, new Date()))}</>}
        </>
      }
    >
      {value.size === 0
        ? "Balances are off"
        : [...value].map(([currency, minor]) => (
            <span key={currency} className="block">
              {formatMoney(minor, currency)}
            </span>
          ))}
    </Waiting>
  );
}

function Summary({ data }: { data: ReconPageData }) {
  if (openOf(data.reconSummary) === 0) {
    return (
      <section aria-label="Open exceptions summary" className="mb-5 flex items-center gap-5 border-t pt-5 md:gap-8">
        <ArtIcon name="shield" className="size-24 shrink-0 md:size-[7.5rem]" />
        <div>
          <h2 className="font-display text-[1.75rem] leading-[0.95] md:text-[2.1rem]">Everything adds up</h2>
          <p className="text-muted-foreground mt-1.5 text-sm">No open exceptions.</p>
        </div>
      </section>
    );
  }

  const buckets = BUCKETS.map((bucket) => {
    const rows = data.reconSummary.byAge.filter((row) => row.bucket === bucket);
    return { bucket, rows, count: rows.reduce((sum, row) => sum + row.count, 0) };
  });
  return (
    <section aria-label="Open exceptions summary" className="border-t pt-7">
      <div aria-hidden className="flex h-3 gap-1">
        {buckets.map(({ bucket, count }) => count > 0 && <span key={bucket} className={`bar-grow rounded-full ${BUCKET_TONE[bucket]}`} style={{ flexGrow: count }} />)}
      </div>
      <dl className="mt-5 grid grid-cols-2 gap-x-6 gap-y-5 md:grid-cols-4">
        {buckets.map(({ bucket, rows, count }) => (
          <div key={bucket}>
            <dt className="text-muted-foreground flex items-center gap-2 text-sm">
              <span aria-hidden className={`size-2 rounded-full ${BUCKET_TONE[bucket]}`} />
              {AGE_BUCKET_LABELS[bucket]}
            </dt>
            <dd className="mt-1">
              <span className="font-semibold">{count === 0 ? "None" : `${count.toLocaleString("en-US")} open`}</span>
              {rows.filter((row) => row.currency).map((row) => (
                <span key={row.currency} className="text-muted-foreground tabular block text-sm">
                  {formatMoney(row.valueMinor, row.currency)}
                </span>
              ))}
            </dd>
          </div>
        ))}
      </dl>
    </section>
  );
}

function Filters({ status, kind, owner, currency }: { status: ReconStatus; kind?: string; owner?: string; currency?: string }) {
  return (
    <Form className={styles.filters} action="/recon">
      <label className={styles.field}>
        Status
        <select name="status" defaultValue={status} className={styles.select}>
          {STATUSES.map((s) => (
            <option key={s} value={s}>
              {humanize(s)}
            </option>
          ))}
        </select>
      </label>
      <label className={styles.field}>
        Kind
        <select name="kind" defaultValue={kind ?? ""} className={styles.select}>
          <option value="">Any</option>
          {KINDS.map((k) => (
            <option key={k} value={k}>
              {humanize(k)}
            </option>
          ))}
        </select>
      </label>
      <label className={styles.field}>
        Owner
        <input name="owner" defaultValue={owner} placeholder="e.g. finance" className={styles.input} />
      </label>
      <label className={styles.field}>
        Currency
        <input name="currency" defaultValue={currency} placeholder="USD" maxLength={3} className={styles.input} />
      </label>
      <button type="submit" className={styles.button}>
        Apply
      </button>
      <Link href="/recon" className={styles.buttonGhost}>
        Clear
      </Link>
    </Form>
  );
}

// What each kind means, for whoever is on duty.
const KIND_MEANING: Record<string, string> = {
  missing_internal: "Stripe has it, our ledger does not",
  missing_external: "Our ledger has it, Stripe does not",
  mismatch: "Both have it, with different amounts",
  drift: "A balance is not the sum of its entries",
};

// Oldest first, one line each. Everything else about an exception opens in place.
function Exceptions({ rows }: { rows: ReconException[] }) {
  if (rows.length === 0) return <Empty>No exceptions match these filters.</Empty>;
  const oldestFirst = [...rows].sort((a, b) => Number(!!a.resolvedAt) - Number(!!b.resolvedAt) || a.openedAt.localeCompare(b.openedAt));
  return (
    <ul className="divide-y border-y text-sm">
      {oldestFirst.map((row) => (
        <li key={row.id}>
          <details className="group">
            <summary className="hover:bg-accent/40 focus-visible:ring-ring/60 grid cursor-pointer list-none grid-cols-[1fr_auto] items-center gap-x-4 gap-y-1 px-0.5 py-2.5 outline-none focus-visible:ring-[3px] focus-visible:ring-inset md:grid-cols-[minmax(0,1.3fr)_minmax(0,1fr)_7rem_7.5rem_4.5rem_1.25rem] [&::-webkit-details-marker]:hidden">
              <span className="min-w-0 md:contents">
                <span className="block font-medium">{KIND_MEANING[row.kind] ?? humanize(row.kind)}</span>
                <span className="text-muted-foreground block truncate font-mono text-xs">{row.reference}</span>
              </span>
              <span className="tabular text-right font-semibold">{formatMoney(row.amountMinor, row.currency)}</span>
              <span className="max-md:order-last max-md:text-right">
                {row.owner === "unassigned" ? <Pill tone="warn">Unassigned</Pill> : <Pill>{row.owner.includes(" ") ? row.owner : humanize(row.owner)}</Pill>}
              </span>
              <span className="text-muted-foreground tabular md:text-right" title={`Opened ${formatTime(row.openedAt)}`}>
                {row.resolvedAt ? "Resolved" : formatAge(row.ageSeconds)}
              </span>
              <ChevronRight className="text-muted-foreground size-4 transition-transform group-open:rotate-90 motion-reduce:transition-none max-md:hidden" aria-hidden />
            </summary>
            <dl className={`${styles.dl} bg-accent/50 mt-1 mb-4 rounded-[1.25rem] p-5`}>
              <dt>Kind</dt>
              <dd>{humanize(row.kind)}</dd>
              <dt>Source</dt>
              <dd>{humanize(row.source)}</dd>
              {row.stripeId && (
                <>
                  <dt>Stripe</dt>
                  <dd className={styles.mono}>{row.stripeId}</dd>
                </>
              )}
              {isUuid(row.internalId) && (
                <>
                  <dt>Ledger</dt>
                  <dd>
                    <Link href={`/ledger?q=${row.internalId}`} className={styles.mono}>
                      {row.internalId}
                    </Link>
                  </dd>
                </>
              )}
              <dt>Opened</dt>
              <dd>{formatTime(row.openedAt)}</dd>
              <dt>Last seen</dt>
              <dd>{formatTime(row.lastSeenAt)}</dd>
              {row.resolvedAt && (
                <>
                  <dt>Resolution</dt>
                  <dd>
                    {humanize(row.resolution)}
                    {row.resolvedBy ? ` by ${row.resolvedBy}` : ""}, {formatTime(row.resolvedAt)}
                  </dd>
                </>
              )}
              {row.note && (
                <>
                  <dt>Note</dt>
                  <dd>{row.note}</dd>
                </>
              )}
              <dt>Evidence</dt>
              <dd>
                <JsonDetails value={row.detail} label="Show" />
              </dd>
            </dl>
          </details>
        </li>
      ))}
    </ul>
  );
}

function stat(stats: Record<string, unknown> | null, key: string): string {
  const value = stats?.[key];
  return value === undefined || value === null ? "—" : String(value);
}

function RunsTable({ runs }: { runs: ReconRun[] }) {
  if (runs.length === 0) return <Empty>No reconciliation runs yet.</Empty>;
  return (
    <ScrollBox className={styles.tableWrap}>
      <table className={styles.table}>
        <thead>
          <tr>
            <th>
              <span className={styles.wide}>Started</span>
              <span className="md:hidden">Run</span>
            </th>
            <th className={styles.wide}>Type</th>
            <th className="max-md:pr-0.5! max-md:text-right!">Status</th>
            <th className={styles.wide}>Window</th>
            <th className={cn(styles.num, styles.wide)}>Matched</th>
            <th className={cn(styles.num, styles.wide)}>Opened</th>
            <th className={cn(styles.num, styles.wide)}>Closed</th>
            <th className={cn(styles.num, styles.wide)}>Seconds</th>
          </tr>
        </thead>
        <tbody>
          {runs.map((run) => (
            <tr key={run.id}>
              <td>
                <span className="block font-medium md:hidden">{humanize(run.runType)}</span>
                <span className="max-md:text-muted-foreground max-md:mt-1 max-md:block max-md:text-xs">{formatTime(run.createdAt)}</span>
                {run.stats && (
                  <span className="text-muted-foreground block text-xs md:hidden">
                    {stat(run.stats, "matched")} matched, {stat(run.stats, "exceptions_opened")} opened, {stat(run.stats, "exceptions_closed")} closed
                  </span>
                )}
              </td>
              <td className={styles.wide}>{humanize(run.runType)}</td>
              <td className="max-md:pr-0.5! max-md:text-right max-md:whitespace-normal!">
                <StatusPill status={run.status} />
                {run.error && <div className={styles.muted}>{run.error}</div>}
              </td>
              <td className={cn("text-muted-foreground", styles.wide)}>
                {run.windowStart || run.windowEnd ? `${formatTime(run.windowStart)} to ${formatTime(run.windowEnd)}` : "—"}
              </td>
              <td className={cn(styles.num, styles.wide)}>{stat(run.stats, "matched")}</td>
              <td className={cn(styles.num, styles.wide)}>{stat(run.stats, "exceptions_opened")}</td>
              <td className={cn(styles.num, styles.wide)}>{stat(run.stats, "exceptions_closed")}</td>
              <td className={cn(styles.num, styles.wide)}>{stat(run.stats, "seconds")}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </ScrollBox>
  );
}
