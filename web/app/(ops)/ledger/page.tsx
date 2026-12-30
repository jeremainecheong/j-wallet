import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { DataError, Empty, Loading, Pill } from "@/components/ops/parts";
import { opsQuery } from "@/lib/ops/client";
import { accountOwner, accountPlace, journalName, moved } from "@/lib/ops/accounts";
import { formatMoney, formatTime } from "@/lib/ops/format";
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
        {lookup.journals.length} {lookup.journals.length === 1 ? "entry" : "entries"}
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
  const currency = journal.postings[0]?.currency ?? "USD";
  const total = formatMoney(moved(journal.postings), currency);
  // What went out comes first, then where it arrived.
  const lines = [...journal.postings].sort((a, b) => Number(BigInt(a.amountMinor) - BigInt(b.amountMinor)));
  return (
    <article className={styles.journal} aria-label={`Journal ${journal.id}`}>
      <div className={styles.journalHead}>
        <strong className="text-base">{journalName(journal.kind)}</strong>
        <span className={styles.muted}>{formatTime(journal.createdAt)}</span>
        {journal.reversesJournalId && (
          <Link href={`/ledger?q=${journal.reversesJournalId}`} className="text-primary text-xs underline-offset-4 hover:underline">
            Puts back another entry
          </Link>
        )}
        <span className="ml-auto">{journal.balanced ? <Pill tone="ok">Balanced</Pill> : <Pill tone="bad">Does not sum to zero</Pill>}</span>
      </div>
      <table className={`${styles.table} max-sm:[&_td]:px-1.5 max-sm:[&_th]:px-1.5`}>
        <thead>
          <tr>
            <th>Account</th>
            <th className={`${styles.num} max-sm:hidden`}>Out</th>
            <th className={`${styles.num} max-sm:hidden`}>In</th>
            <th className={`${styles.num} sm:hidden`}>Amount</th>
          </tr>
        </thead>
        <tbody>
          {lines.map((p) => {
            const amount = BigInt(p.amountMinor);
            return (
              <tr key={p.id}>
                <td>
                  <span className="font-medium">{accountOwner(p.account)}</span>
                  <div className={styles.muted}>{accountPlace(p.account)}</div>
                </td>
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
        {journal.balanced && (
          <tfoot className="border-border border-t font-medium">
            <tr>
              <td>Out and in are the same</td>
              <td className={`${styles.num} whitespace-nowrap max-sm:hidden`}>{total}</td>
              <td className={`${styles.num} whitespace-nowrap`}>{total}</td>
            </tr>
          </tfoot>
        )}
      </table>
      <details className={styles.muted}>
        <summary className="hover:text-foreground w-fit cursor-pointer py-1">Numbers and account names</summary>
        <div className={`${styles.mono} mt-2 space-y-1.5 break-all`}>
          <div>journal {journal.id}</div>
          <div>
            {journal.referenceType}:<Link href={`/ledger?q=${journal.referenceType}:${journal.referenceId}`} className="text-primary hover:underline">{journal.referenceId}</Link>
          </div>
          {journal.reversesJournalId && <div>reverses {journal.reversesJournalId}</div>}
          {lines.map(({ id, account }) => (
            <div key={id}>
              {account.ownerType}.{account.purpose} {account.id}
              {account.ownerId && `, owner ${account.ownerId}`}
            </div>
          ))}
        </div>
      </details>
    </article>
  );
}
