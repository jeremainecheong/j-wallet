import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { DataError, Empty, Loading, OpsHead, Pill } from "@/components/ops/parts";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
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
      <OpsHead title="Ledger lookup">
        Where every cent of a payment, payout, refund, dispute or transfer went. Paste its number. A shop finds it on the
        order, under For your records.
      </OpsHead>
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
      <form method="get" role="search" className="flex flex-wrap items-end gap-3">
        <div className="grid min-w-0 flex-1 basis-72 gap-2">
          <Label htmlFor="ledger-number">Payment, payout, refund or dispute number</Label>
          <Input id="ledger-number" name="q" defaultValue={q} placeholder="041d223f-001d-4962-89d6-8a460a4f8dfe" required autoComplete="off" spellCheck={false} className="h-14 px-5 font-mono text-sm md:text-base" />
        </div>
        <Button type="submit" size="xl" className="max-sm:w-full">
          Look up
        </Button>
      </form>
      {q ? (
        <Results q={q} />
      ) : (
        <div className="flex items-center gap-5 border-y py-5 md:gap-8">
          <ArtIcon name="shield" className="size-24 shrink-0 md:size-[7.5rem]" />
          <p className="text-muted-foreground max-w-xs text-pretty">Look something up to see where every cent of it went.</p>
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
    <section aria-labelledby="entries" className="space-y-8">
      <div className="flex flex-wrap items-center gap-3">
        <h2 id="entries" className="font-display text-2xl">
          {lookup.journals.length} {lookup.journals.length === 1 ? "entry" : "entries"}
        </h2>
        {unbalanced > 0 ? <Pill tone="bad">{unbalanced} unbalanced</Pill> : <Pill tone="ok">all balanced</Pill>}
      </div>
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
    <article className="grid gap-x-14 gap-y-4 border-t pt-6 xl:grid-cols-[17rem_minmax(0,1fr)]" aria-label={`Journal ${journal.id}`}>
      <div className="space-y-2 text-sm">
        <h3 className="text-[1.15rem] font-semibold tracking-tight">{journalName(journal.kind)}</h3>
        <p className="text-muted-foreground">{formatTime(journal.createdAt)}</p>
        <p>{journal.balanced ? <Pill tone="ok">Balanced</Pill> : <Pill tone="bad">Does not sum to zero</Pill>}</p>
        {journal.reversesJournalId && (
          <p>
            <Link href={`/ledger?q=${journal.reversesJournalId}`} className="text-primary underline-offset-4 hover:underline">
              Puts back another entry
            </Link>
          </p>
        )}
      </div>
      <div className="min-w-0 space-y-3">
      <table className={`${styles.table} max-sm:[&_td]:px-1.5 max-sm:[&_th]:px-1.5`}>
        <thead>
          <tr>
            <th>Account</th>
            <th className={`${styles.num} max-sm:hidden`}>Out</th>
            <th className={`${styles.num} max-sm:hidden sm:pr-0.5!`}>In</th>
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
                <td className={`${styles.num} whitespace-nowrap max-sm:hidden sm:pr-0.5!`}>{amount > BigInt(0) ? formatMoney(amount, p.currency) : ""}</td>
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
      </div>
    </article>
  );
}
