import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DataError, Empty, Loading, Pill } from "@/components/ops/parts";
import { opsQuery } from "@/lib/ops/client";
import { formatMoney, formatTime, humanize } from "@/lib/ops/format";
import { LEDGER_LOOKUP, type Journal, type LedgerLookupData } from "@/lib/ops/queries";
import styles from "../ops.module.css";

export const metadata: Metadata = { title: "Ledger lookup" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function LedgerPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <h1 className={styles.pageTitle}>Ledger lookup</h1>
      <p className={styles.lead}>
        Every journal behind a payment, payout, refund, dispute or transfer, with each posting and the account it hit.
        Enter a journal id, a reference id, or <span className={styles.mono}>type:id</span> (for example{" "}
        <span className={styles.mono}>dispute:…</span>).
      </p>
      <Suspense fallback={<Loading />}>
        <LedgerContent searchParams={searchParams} />
      </Suspense>
    </>
  );
}

async function LedgerContent({ searchParams }: { searchParams: SearchParams }) {
  const raw = (await searchParams).q;
  const q = (Array.isArray(raw) ? raw[0] : raw)?.trim() ?? "";

  return (
    <>
      <form className={styles.filters} method="get" role="search">
        <label className={styles.field}>
          Journal or reference
          <input name="q" defaultValue={q} placeholder="UUID or type:UUID" className={styles.inputWide}
            autoComplete="off" spellCheck={false} />
        </label>
        <button type="submit" className={styles.button}>
          Look up
        </button>
      </form>
      {q && <Results q={q} />}
    </>
  );
}

async function Results({ q }: { q: string }) {
  let lookup: LedgerLookupData["ledgerLookup"];
  try {
    lookup = (await opsQuery<LedgerLookupData>(LEDGER_LOOKUP, { query: q })).ledgerLookup;
  } catch (error) {
    return <DataError error={error} />;
  }

  if (!lookup.referenceId) return <Empty>That is not a UUID or type:UUID.</Empty>;
  if (lookup.journals.length === 0) return <Empty>No journals for {q}.</Empty>;

  const unbalanced = lookup.journals.filter((j) => !j.balanced).length;
  return (
    <section className={styles.section}>
      <p>
        {lookup.journals.length} journal{lookup.journals.length === 1 ? "" : "s"}
        {unbalanced > 0 ? (
          <>
            {" "}
            · <Pill tone="bad">{unbalanced} unbalanced</Pill>
          </>
        ) : (
          <>
            {" "}
            · <Pill tone="ok">all balanced</Pill>
          </>
        )}
      </p>
      {lookup.journals.map((journal) => (
        <JournalCard key={journal.id} journal={journal} />
      ))}
    </section>
  );
}

function JournalCard({ journal }: { journal: Journal }) {
  return (
    <article className={styles.journal} aria-label={`Journal ${journal.id}`}>
      <div className={styles.journalHead}>
        <strong>{humanize(journal.kind)}</strong>
        <span className={styles.mono}>
          {journal.referenceType}:
          <Link href={`/ledger?q=${journal.referenceType}:${journal.referenceId}`}>{journal.referenceId}</Link>
        </span>
        <span className={styles.muted}>{formatTime(journal.createdAt)}</span>
        {journal.reversesJournalId && (
          <span>
            reverses{" "}
            <Link href={`/ledger?q=${journal.reversesJournalId}`} className={styles.mono}>
              {journal.reversesJournalId}
            </Link>
          </span>
        )}
        <span style={{ marginLeft: "auto" }}>
          {journal.balanced ? <Pill tone="ok">Balanced</Pill> : <Pill tone="bad">Does not sum to zero</Pill>}
        </span>
      </div>
      <div className={`${styles.muted} ${styles.mono}`} style={{ padding: "6px 12px 0" }}>
        journal {journal.id}
      </div>
      <table className={styles.table}>
        <thead>
          <tr>
            <th>Account</th>
            <th>Owner</th>
            <th className={styles.num}>Out</th>
            <th className={styles.num}>In</th>
          </tr>
        </thead>
        <tbody>
          {journal.postings.map((p) => {
            const amount = BigInt(p.amountMinor);
            return (
              <tr key={p.id}>
                <td>
                  {humanize(p.account.ownerType)} · {p.account.purpose}
                  <div className={`${styles.mono} ${styles.muted}`}>{p.account.id}</div>
                </td>
                <td className={styles.mono}>{p.account.ownerId ?? <span className={styles.muted}>platform</span>}</td>
                <td className={styles.num}>{amount < BigInt(0) ? formatMoney(-amount, p.currency) : ""}</td>
                <td className={styles.num}>{amount > BigInt(0) ? formatMoney(amount, p.currency) : ""}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </article>
  );
}
