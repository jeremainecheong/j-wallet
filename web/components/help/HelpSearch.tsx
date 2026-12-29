"use client";

import Link from "next/link";
import { useDeferredValue, useState } from "react";
import { Search } from "@/components/icons";
import { type Entry, searchHelp } from "@/lib/help/search";

/** The question box. The index below it gives way to what was found. */
export function HelpSearch({ entries, children }: { entries: Entry[]; children: React.ReactNode }) {
  const [query, setQuery] = useState("");
  const asked = useDeferredValue(query.trim());
  const found = searchHelp(entries, asked);
  return (
    <>
      <form role="search" className="relative mt-8 max-w-xl" onSubmit={(event) => event.preventDefault()}>
        <Search className="text-muted-foreground pointer-events-none absolute top-1/2 left-5 size-5 -translate-y-1/2" aria-hidden />
        <input
          type="search"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          aria-label="Search for help"
          placeholder="Where is my refund?"
          enterKeyHint="search"
          autoComplete="off"
          className="bg-card border-input placeholder:text-muted-foreground focus-visible:border-ring focus-visible:ring-ring/50 h-14 w-full rounded-full border pr-6 pl-13 text-base shadow-xs outline-none focus-visible:ring-[3px]"
        />
      </form>
      <div role="status" className="sr-only">
        {asked && (found.length === 1 ? "1 answer found" : `${found.length} answers found`)}
      </div>
      {asked ? (
        <section aria-label="Answers" className="mt-10 max-w-3xl">
          {found.length > 0 ? (
            <ul className="divide-y border-y">
              {found.map((one) => (
                <li key={one.slug}>
                  <ArticleLink {...one} />
                </li>
              ))}
            </ul>
          ) : (
            <p className="text-muted-foreground max-w-prose text-pretty">
              We have not written about that yet. Try other words, or{" "}
              <Link href="/help/contact" className="text-foreground underline underline-offset-4">
                ask us
              </Link>
              .
            </p>
          )}
        </section>
      ) : (
        children
      )}
    </>
  );
}

export function ArticleLink({ slug, title, summary }: Pick<Entry, "slug" | "title" | "summary">) {
  return (
    <Link href={`/help/${slug}`} className="group block py-4 outline-none">
      <span className="font-medium underline-offset-4 group-hover:underline group-focus-visible:underline">{title}</span>
      <span className="text-muted-foreground mt-0.5 block text-sm text-pretty">{summary}</span>
    </Link>
  );
}
