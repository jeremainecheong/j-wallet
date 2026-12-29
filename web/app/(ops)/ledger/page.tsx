import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { DataError, Empty, Loading, Pill } from "@/components/ops/parts";
import { opsQuery } from "@/lib/ops/client";
import { formatMoney, formatTime, humanize } from "@/lib/ops/format";
import { LEDGER_LOOKUP, type Journal, type LedgerLookupData } from "@/lib/ops/queries";
import { ui as styles } from "@/components/ops/ui";

export const metadata: Metadata = { title: "Ledger lookup" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function LedgerPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <h1 className={styles.pageTitle}>Ledger lookup</h1>
      <p className={styles.lead}>
        Where every cent of a payment, payout, refund, dispute or transfer went. Paste its number. A shop finds it on the
        order, under For your records.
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
          Payment, payout, refund or dispute number
          <input name="q" defaultValue={q} placeholder="041d223f-001d-4962-89d6-8a460a4f8dfe" required className={styles.inputWide}
            autoComplete="off" spellCheck={false} />
        </label>
        <button type="submit" className={styles.button}>
          Look up
        </button>
      </form>
      {q ? (
        <Results q={q} />
      ) : (
        <div className="flex flex-col items-center py-10 text-center">
          <ArtIcon name="scale" className="mb-3 size-32" />
          <p className="text-muted-foreground max-w-xs text-sm text-pretty">Look something up to see where every cent of it went.</p>
        </div>
      )}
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

  if (!lookup.referenceId) return <Empty>That does not look like a full number. It has 36 letters, digits and hyphens. Copy all of it and try again.</Empty>;
  if (lookup.journals.length === 0) return <Empty>No money has moved under that number. Check it, or try the payment number instead of the order number.</Empty>;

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
        <span className={`${styles.mono} break-all`}>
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
        <span className="ml-auto">
          {journal.balanced ? <Pill tone="ok">Balanced</Pill> : <Pill tone="bad">Does not sum to zero</Pill>}
        </span>
      </div>
      <div className={`${styles.muted} ${styles.mono} break-all`}>
        journal {journal.id}
      </div>
      <table className={`${styles.table} max-sm:[&_td]:px-1.5 max-sm:[&_th]:px-1.5`}>
        <thead>
          <tr>
            <th>Account</th>
            <th className="max-md:hidden">Owner</th>
            <th className={`${styles.num} max-sm:hidden`}>Out</th>
            <th className={`${styles.num} max-sm:hidden`}>In</th>
            <th className={`${styles.num} sm:hidden`}>Amount</th>
          </tr>
        </thead>
        <tbody>
          {journal.postings.map((p) => {
            const amount = BigInt(p.amountMinor);
            return (
              <tr key={p.id}>
                <td>
                  {humanize(p.account.ownerType)} · {p.account.purpose}
                  <div className={`${styles.mono} ${styles.muted} break-all`}>{p.account.id}</div>
                  {p.account.ownerId && <div className={`${styles.mono} ${styles.muted} break-all md:hidden`}>owner {p.account.ownerId}</div>}
                </td>
                <td className={`${styles.mono} max-md:hidden`}>{p.account.ownerId ?? <span className={styles.muted}>platform</span>}</td>
                <td className={`${styles.num} whitespace-nowrap max-sm:hidden`}>{amount < BigInt(0) ? formatMoney(-amount, p.currency) : ""}</td>
                <td className={`${styles.num} whitespace-nowrap max-sm:hidden`}>{amount > BigInt(0) ? formatMoney(amount, p.currency) : ""}</td>
                <td className={`${styles.num} whitespace-nowrap sm:hidden`}>
                  {amount > BigInt(0) ? "+" : ""}
                  {formatMoney(amount, p.currency)}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </article>
  );
}
