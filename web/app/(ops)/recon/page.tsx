import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ChevronRight } from "@/components/icons";
import { DataError, Empty, JsonDetails, Loading, Pill, StatusPill } from "@/components/ops/parts";
import { opsQuery } from "@/lib/ops/client";
import { AGE_BUCKET_LABELS, formatAge, formatMoney, formatTime, humanize, isUuid, secondsBetween } from "@/lib/ops/format";
import { RECON_PAGE, type ReconException, type ReconPageData, type ReconRun, type ReconStatus } from "@/lib/ops/queries";
import { ui as styles } from "@/components/ops/ui";

export const metadata: Metadata = { title: "Reconciliation" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

const KINDS = ["missing_internal", "missing_external", "mismatch", "drift"];
const STATUSES: ReconStatus[] = ["OPEN", "RESOLVED", "ALL"];

function param(params: Record<string, string | string[] | undefined>, key: string): string | undefined {
  const value = params[key];
  const text = (Array.isArray(value) ? value[0] : value)?.trim();
  return text ? text : undefined;
}

export default function ReconciliationPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <h1 className={styles.pageTitle}>Reconciliation</h1>
      <p className={styles.lead}>
        Our ledger against Stripe&apos;s balance transactions. Recon never moves money: an exception stays open until someone
        explains it.
      </p>
      <Suspense fallback={<Loading />}>
        <ReconContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function ReconContent({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const statusParam = param(params, "status")?.toUpperCase();
  const filters = {
    status: STATUSES.includes(statusParam as ReconStatus) ? (statusParam as ReconStatus) : "OPEN",
    kind: param(params, "kind"),
    owner: param(params, "owner"),
    currency: param(params, "currency")?.toUpperCase(),
  };

  let data: ReconPageData;
  try {
    data = await opsQuery<ReconPageData>(RECON_PAGE, filters);
  } catch (error) {
    return <DataError error={error} />;
  }

  return (
    <>
      <Summary data={data} />
      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Exceptions</h2>
        <Filters {...filters} />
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
// The older the exception, the brighter its part of the bar.
const BUCKET_TONE: Record<string, string> = { lt_1d: "bg-white/20", d1_3: "bg-white/40", d3_7: "bg-white/70", gt_7d: "bg-white" };

function Summary({ data }: { data: ReconPageData }) {
  const { byKind, byAge, oldestOpenedAt } = data.reconSummary;
  const open = byKind.reduce((sum, row) => sum + row.count, 0);
  const value = new Map<string, bigint>();
  for (const row of byKind) {
    // A balance that drifted has no amount to add up. It still counts as open.
    if (row.currency) value.set(row.currency, (value.get(row.currency) ?? BigInt(0)) + BigInt(row.valueMinor));
  }

  if (open === 0) {
    return (
      <section aria-label="Open exceptions summary" className="bg-vault ring-foil flex flex-col items-center rounded-[2rem] px-6 py-12 text-center">
        <ArtIcon name="scale" className="mb-3 size-28" />
        <h2 className="font-display text-2xl">Everything adds up</h2>
        <p className="text-vault-muted mt-2">No open exceptions.</p>
      </section>
    );
  }

  const buckets = BUCKETS.map((bucket) => {
    const rows = byAge.filter((row) => row.bucket === bucket);
    return { bucket, rows, count: rows.reduce((sum, row) => sum + row.count, 0) };
  });
  return (
    <section aria-label="Open exceptions summary" className="bg-vault ring-foil rounded-[2rem] p-6 md:p-8">
      <div className="flex flex-wrap items-end justify-between gap-x-10 gap-y-4">
        <div>
          <h2 className="text-vault-muted text-sm">Unexplained</h2>
          {[...value].map(([currency, minor]) => (
            <p key={currency} className="tabular mt-1 text-[2.2rem] leading-tight font-semibold tracking-tight md:text-[3rem]">
              {formatMoney(minor, currency)}
            </p>
          ))}
          {value.size === 0 && <p className="mt-1 text-[2.2rem] leading-tight font-semibold tracking-tight md:text-[3rem]">Balances are off</p>}
        </div>
        <p className="text-vault-muted text-sm">
          <span className="text-vault-foreground font-medium">{open} open</span>
          {oldestOpenedAt && <>, the oldest for {formatAge(secondsBetween(oldestOpenedAt, new Date()))}</>}
        </p>
      </div>
      <div aria-hidden className="mt-7 flex h-3 gap-1">
        {buckets.map(({ bucket, count }) => count > 0 && <span key={bucket} className={`bar-grow rounded-full ${BUCKET_TONE[bucket]}`} style={{ flexGrow: count }} />)}
      </div>
      <dl className="mt-5 grid grid-cols-2 gap-x-6 gap-y-5 md:grid-cols-4">
        {buckets.map(({ bucket, rows, count }) => (
          <div key={bucket}>
            <dt className="text-vault-muted flex items-center gap-2 text-sm">
              <span aria-hidden className={`size-2 rounded-full ${BUCKET_TONE[bucket]}`} />
              {AGE_BUCKET_LABELS[bucket]}
            </dt>
            <dd className="mt-1">
              <span className="font-semibold">{count === 0 ? "None" : `${count} open`}</span>
              {rows.filter((row) => row.currency).map((row) => (
                <span key={row.currency} className="text-vault-muted tabular block text-sm">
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
    <form className={styles.filters} method="get">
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
    </form>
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
    <ul className="border-border/60 -mx-6 -mb-6 divide-y border-t">
      {oldestFirst.map((row) => (
        <li key={row.id}>
          <details className="group">
            <summary className="hover:bg-accent/40 focus-visible:ring-ring/60 grid cursor-pointer list-none grid-cols-[1fr_auto] items-center gap-x-4 gap-y-1 px-6 py-4 outline-none focus-visible:ring-[3px] focus-visible:ring-inset md:grid-cols-[1fr_9rem_8rem_7rem_1.25rem] [&::-webkit-details-marker]:hidden">
              <span className="min-w-0">
                <span className="block font-medium">{KIND_MEANING[row.kind] ?? humanize(row.kind)}</span>
                <span className="text-muted-foreground block truncate font-mono text-xs">{row.reference}</span>
              </span>
              <span className="tabular text-right font-semibold">{formatMoney(row.amountMinor, row.currency)}</span>
              <span className="max-md:order-last max-md:text-right">
                {row.owner === "unassigned" ? <Pill tone="warn">Unassigned</Pill> : <Pill>{row.owner.includes(" ") ? row.owner : humanize(row.owner)}</Pill>}
              </span>
              <span className="text-muted-foreground tabular text-sm md:text-right" title={`Opened ${formatTime(row.openedAt)}`}>
                {row.resolvedAt ? "Resolved" : formatAge(row.ageSeconds)}
              </span>
              <ChevronRight className="text-muted-foreground size-4 transition-transform group-open:rotate-90 motion-reduce:transition-none max-md:hidden" aria-hidden />
            </summary>
            <dl className={`${styles.dl} bg-foreground/3 px-6 py-5`}>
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
    <div className={styles.tableWrap}>
      <table className={styles.table}>
        <thead>
          <tr>
            <th>Started</th>
            <th>Type</th>
            <th>Status</th>
            <th>Window</th>
            <th className={styles.num}>Matched</th>
            <th className={styles.num}>Opened</th>
            <th className={styles.num}>Closed</th>
            <th className={styles.num}>Seconds</th>
            <th>Python runtime</th>
          </tr>
        </thead>
        <tbody>
          {runs.map((run) => (
            <tr key={run.id}>
              <td>{formatTime(run.createdAt)}</td>
              <td>{humanize(run.runType)}</td>
              <td>
                <StatusPill status={run.status} />
                {run.error && <div className={styles.muted}>{run.error}</div>}
              </td>
              <td className="text-muted-foreground">
                {run.windowStart || run.windowEnd ? `${formatTime(run.windowStart)} to ${formatTime(run.windowEnd)}` : "—"}
              </td>
              <td className={styles.num}>{stat(run.stats, "matched")}</td>
              <td className={styles.num}>{stat(run.stats, "exceptions_opened")}</td>
              <td className={styles.num}>{stat(run.stats, "exceptions_closed")}</td>
              <td className={styles.num}>{stat(run.stats, "seconds")}</td>
              <td className="text-muted-foreground whitespace-nowrap">
                {run.stats ? `${stat(run.stats, "threads")} threads, GIL ${run.stats.gil_enabled ? "on" : "off"}` : "—"}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
