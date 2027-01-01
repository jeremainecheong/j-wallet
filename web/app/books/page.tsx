import type { Metadata } from "next";
import Link from "next/link";
import { connection } from "next/server";
import { Suspense } from "react";
import { OnThisDevice } from "@/components/books/OnThisDevice";
import { TryToCheat } from "@/components/books/TryToCheat";
import { Page } from "@/components/motion/Page";
import { PAGE } from "@/components/site/page";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { ChevronDownIcon } from "@/components/icons";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { BooksRecord } from "@/lib/books/record";
import { readBooks } from "@/lib/books/server";
import { count } from "@/lib/books/words";
import { siteOrigin } from "@/lib/origin";

export const metadata: Metadata = {
  title: "The sealed record",
  description: "Every payment on jwallet goes into a record that nobody, not even us, can change without your phone noticing.",
};

export default function BooksPage() {
  return (
    <Page>
      <div className="flex min-h-dvh flex-col">
        <PublicHeader />
        <main className="flex-1 pb-20 md:pb-28">
          <div className={`${PAGE} pt-12 md:pt-20`}>
            <Suspense fallback={<Waiting />}>
              <Hero />
            </Suspense>
          </div>
          <div className={`${PAGE} mt-14 space-y-16 md:mt-20 md:space-y-28`}>
            <Section title="Try to cheat" lead="Eight payments, sealed. Pick one and change the past. The seals are real, only the customers are invented.">
              <TryToCheat />
            </Section>
            <Section title="How it holds">
              <dl className="grid gap-8 md:grid-cols-3">
                {[
                  ["Written once", "Every movement of money becomes one entry at the end of the record. Entries are only ever added. A refund is a new entry, never a correction."],
                  ["Sealed together", "Each new entry changes one short seal that stands for all of them. Alter anything, however old, and the seal comes out different."],
                  ["Remembered by you", "Check a payment and your device keeps the seal. From then on we cannot show you another past, because you have the first one."],
                ].map(([title, text]) => (
                  <div key={title}>
                    <dt className="font-medium">{title}</dt>
                    <dd className="text-muted-foreground mt-2 text-pretty">{text}</dd>
                  </div>
                ))}
              </dl>
              <p className="text-muted-foreground max-w-prose text-pretty">
                This does not make a change impossible. It means one cannot stay hidden from anybody who looked before. And it says nothing about what is written: a wrong entry is sealed as faithfully as a right one.
              </p>
            </Section>
            <Section title="Your payment stays yours" lead="The proof you save shows your own side of the payment. Other lines of the same entry appear only as seals, and no name, email or shop is in it.">
              <Button asChild size="lg">
                <Link href="/wallet?view=activity">Check one of your payments</Link>
              </Button>
            </Section>
            <Section folded title="Check without our pages" lead="This page is ours, so do not take its word either. One small file checks a saved proof on your own computer, and tells you if the record ever loses something it showed you before.">
              <Suspense fallback={<Skeleton className="h-28 rounded-2xl" />}>
                <Commands />
              </Suspense>
            </Section>
            <Suspense fallback={null}>
              <Details />
            </Suspense>
          </div>
        </main>
        <PublicFooter />
      </div>
    </Page>
  );
}

const seconds = (iso: string) => Date.parse(iso) / 1000;

async function Hero() {
  await connection();
  const books = await readBooks();
  return (
    <div className="rise-in">
      <h1 className="font-display text-[2.1rem] leading-[0.94] text-balance md:text-[2.9rem]">
        {books ? (
          <>
            <span className="tabular block text-[3.9rem] leading-[0.95] tracking-[-0.045em] big-text:text-[18vw] md:text-[6.5rem]">{count(books.size)}</span> entries. None can change behind your back.
          </>
        ) : (
          "Nothing can change behind your back."
        )}
      </h1>
      <div className="mt-6 space-y-2">
        {books ? (
          <>
            <OnThisDevice checkpoint={books.checkpoint} publicKey={books.public_key} />
            <p className="text-muted-foreground text-sm">
              Last sealed <Time at={seconds(books.sealed_at)} />
            </p>
          </>
        ) : (
          <p className="text-muted-foreground max-w-lg text-pretty">The record does not answer just now. Payments are not affected.</p>
        )}
      </div>
    </div>
  );
}

async function Commands() {
  await connection();
  const site = await siteOrigin();
  return (
    <div className="space-y-4">
      <pre className="bg-muted overflow-x-auto rounded-2xl p-5 text-sm leading-relaxed" tabIndex={0} aria-label="Commands">
        <code>{`curl -O ${site}/check-receipt.py\npython3 check-receipt.py jwallet-receipt.json ${site}\npython3 check-receipt.py ${site}`}</code>
      </pre>
      <p className="text-muted-foreground max-w-prose text-sm text-pretty">
        The second line checks a proof you saved. The third needs no payment: run it now and again, and it compares the record with the last time. You need Python and nothing else.
      </p>
    </div>
  );
}

async function Details() {
  await connection();
  const books = await readBooks();
  return books && <Numbers books={books} />;
}

function Numbers({ books }: { books: BooksRecord }) {
  const [origin, size, seal] = books.checkpoint.split("\n");
  const rows: [string, React.ReactNode][] = [
    ["Name", origin],
    ["Entries", count(Number(size))],
    ["Seal", seal],
    ["Our public key", books.public_key],
  ];
  return (
    <Section folded title="The record right now">
      <dl className="divide-y rounded-2xl border text-sm">
        {rows.map(([name, value]) => (
          <div key={name} className="grid gap-1 px-5 py-4 sm:grid-cols-[10rem_minmax(0,1fr)]">
            <dt className="text-muted-foreground">{name}</dt>
            <dd className="font-mono text-xs leading-5 break-all">{value}</dd>
          </div>
        ))}
        <div className="grid gap-1 px-5 py-4 sm:grid-cols-[10rem_minmax(0,1fr)]">
          <dt className="text-muted-foreground">Started</dt>
          <dd>
            <Time at={seconds(books.opened_at)} />
          </dd>
        </div>
      </dl>
      {books.publications.length > 0 && (
        <div>
          <h3 className="font-medium">Kept by others too</h3>
          <p className="text-muted-foreground mt-1 max-w-prose text-sm text-pretty">We hand the seal to a public log run by somebody else, where we cannot take it back.</p>
          <ul className="mt-3 space-y-2 text-sm">
            {books.publications.map((one) => (
              <li key={one.reference}>
                <a className="underline underline-offset-4" href={`https://search.sigstore.dev/?uuid=${encodeURIComponent(one.reference)}`} rel="noreferrer">
                  {count(one.size)} entries
                </a>
                , <Time at={seconds(one.published_at)} />
              </li>
            ))}
          </ul>
        </div>
      )}
      {books.ended.length > 0 && (
        <div>
          <h3 className="font-medium">Earlier records</h3>
          <p className="text-muted-foreground mt-1 max-w-prose text-sm text-pretty">Now and then a record has to start again. When it does, we say so here and why.</p>
          <ul className="mt-3 space-y-2 text-sm">
            {books.ended.slice(0, 5).map((one) => (
              <li key={one.origin}>
                <Time at={seconds(one.ended_at)} />: {one.reason}
              </li>
            ))}
          </ul>
        </div>
      )}
    </Section>
  );
}

function Section({ title, lead, folded = false, children }: { title: string; lead?: string; /** For the few who want it: only its title until it is opened. */ folded?: boolean; children: React.ReactNode }) {
  const heading = <h2 className="font-display text-[2rem] leading-[0.94] md:text-[2.75rem]">{title}</h2>;
  const says = lead && <p className="text-muted-foreground max-w-prose text-pretty">{lead}</p>;
  if (folded)
    return (
      <details className="group border-t pt-6">
        <summary className="focus-visible:ring-ring/50 flex cursor-pointer list-none items-center justify-between gap-5 rounded-lg outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
          {heading}
          <ChevronDownIcon className="size-5 shrink-0 transition-transform group-open:rotate-180 motion-reduce:transition-none" />
        </summary>
        <div className="space-y-6 pt-4">
          {says}
          {children}
        </div>
      </details>
    );
  return (
    <section className="space-y-6">
      <div className="space-y-3">
        {heading}
        {says}
      </div>
      {children}
    </section>
  );
}

function Waiting() {
  return (
    <div aria-busy="true" aria-label="Loading" className="max-w-4xl">
      <h1 className="sr-only">The sealed record</h1>
      <Skeleton className="h-64 rounded-[1.75rem]" />
    </div>
  );
}
