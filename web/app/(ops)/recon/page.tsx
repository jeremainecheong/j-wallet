import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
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
        <ExceptionsTable rows={data.reconExceptions} />
      </section>
      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Recent runs</h2>
        <RunsTable runs={data.reconRuns} />
      </section>
    </>
  );
}

function Summary({ data }: { data: ReconPageData }) {
  const { byKind, byAge, oldestOpenedAt } = data.reconSummary;
  const openCount = byKind.reduce((sum, row) => sum + row.count, 0);
  const valueByCurrency = new Map<string, bigint>();
  for (const row of byKind) {
    const currency = row.currency ?? "???";
    valueByCurrency.set(currency, (valueByCurrency.get(currency) ?? BigInt(0)) + BigInt(row.valueMinor));
  }
  const buckets = Object.keys(AGE_BUCKET_LABELS);
  const currencies = [...new Set(byAge.map((row) => row.currency ?? "???"))].sort();
  const cell = (bucket: string, currency: string) =>
    byAge.find((row) => row.bucket === bucket && (row.currency ?? "???") === currency);

  return (
    <section className="space-y-6" aria-label="Open exceptions summary">
      <div className={styles.tiles}>
        <div className={styles.tile}>
          <div className={styles.tileLabel}>Open exceptions</div>
          <div className={styles.tileValue}>{openCount}</div>
        </div>
        {[...valueByCurrency].map(([currency, value]) => (
          <div className={styles.tile} key={currency}>
            <div className={styles.tileLabel}>Unexplained value, {currency}</div>
            <div className={styles.tileValue}>{formatMoney(value, currency)}</div>
          </div>
        ))}
        <div className={styles.tile}>
          <div className={styles.tileLabel}>Oldest open</div>
          <div className={styles.tileValue}>
            {oldestOpenedAt ? formatAge(secondsBetween(oldestOpenedAt, new Date())) : "—"}
          </div>
        </div>
      </div>

      {openCount > 0 && (
        <div className={styles.section}>
          <h2 className={styles.sectionTitle}>Open by age</h2>
          <div className={styles.tableWrap}>
            <table className={styles.table}>
              <thead>
                <tr>
                  <th>Currency</th>
                  {buckets.map((bucket) => (
                    <th key={bucket} className={styles.num}>
                      {AGE_BUCKET_LABELS[bucket]}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {currencies.map((currency) => (
                  <tr key={currency}>
                    <td>{currency}</td>
                    {buckets.map((bucket) => {
                      const row = cell(bucket, currency);
                      return (
                        <td key={bucket} className={styles.num}>
                          {row ? (
                            <>
                              {formatMoney(row.valueMinor, currency)}
                              <div className={styles.muted}>{row.count} open</div>
                            </>
                          ) : (
                            <span className={styles.muted}>—</span>
                          )}
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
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

function ExceptionsTable({ rows }: { rows: ReconException[] }) {
  if (rows.length === 0) return <Empty>No exceptions match these filters.</Empty>;
  return (
    <div className={styles.tableWrap}>
      <table className={styles.table}>
        <thead>
          <tr>
            <th>Reference</th>
            <th>Kind</th>
            <th>Source</th>
            <th className={styles.num}>Value</th>
            <th className={styles.num}>Age</th>
            <th>Owner</th>
            <th>Last seen</th>
            <th>Resolution</th>
            <th>Evidence</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={row.id}>
              <td>
                <div className={styles.mono}>{row.reference}</div>
                {isUuid(row.internalId) && (
                  <Link href={`/ledger?q=${row.internalId}`} className={styles.mono}>
                    ledger
                  </Link>
                )}
                {row.stripeId && <div className={`${styles.mono} ${styles.muted}`}>{row.stripeId}</div>}
              </td>
              <td>
                <Pill tone={row.kind === "mismatch" || row.kind === "drift" ? "bad" : "warn"}>{humanize(row.kind)}</Pill>
              </td>
              <td>{humanize(row.source)}</td>
              <td className={styles.num}>{formatMoney(row.amountMinor, row.currency)}</td>
              <td className={styles.num} title={`Opened ${formatTime(row.openedAt)}`}>
                {formatAge(row.ageSeconds)}
              </td>
              <td>{row.owner === "unassigned" ? <Pill tone="warn">Unassigned</Pill> : row.owner}</td>
              <td className={styles.muted}>{formatTime(row.lastSeenAt)}</td>
              <td>
                {row.resolvedAt ? (
                  <>
                    <Pill tone="ok">{humanize(row.resolution)}</Pill>
                    <div className={styles.muted}>
                      {row.resolvedBy ? `${row.resolvedBy}, ` : ""}
                      {formatTime(row.resolvedAt)}
                    </div>
                  </>
                ) : (
                  <span className={styles.muted}>Open</span>
                )}
                {row.note && <div>{row.note}</div>}
              </td>
              <td>
                <JsonDetails value={row.detail} />
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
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
