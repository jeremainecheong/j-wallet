"use client";

import Link from "next/link";
import { useDeferredValue, useState } from "react";
import { Search } from "@/components/icons";
import { Band, PAGE } from "@/components/site/Band";
import { type Entry, searchHelp } from "@/lib/help/search";

/** The question, its box on the leather, and the index below it, which gives way to what was found. */
export function HelpSearch({ entries, title, children }: { entries: Entry[]; title: string; children: React.ReactNode }) {
  const [query, setQuery] = useState("");
  const asked = useDeferredValue(query.trim());
  const found = searchHelp(entries, asked);
  return (
    <>
      <Band>
        <h1 className="font-display rise-in text-[2.6rem] leading-[1.04] text-balance md:text-[4.25rem]">{title}</h1>
        <form role="search" className="relative mt-8 max-w-xl" onSubmit={(event) => event.preventDefault()}>
          <Search className="pointer-events-none text-[#74535a] absolute top-1/2 left-5 size-5 -translate-y-1/2" aria-hidden />
          <input
            type="search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            aria-label="Search for help"
            placeholder="Where is my refund?"
            enterKeyHint="search"
            autoComplete="off"
            className="border-transparent bg-white text-[#260c13] placeholder:text-[#74535a] focus-visible:border-ring focus-visible:ring-ring/50 h-14 w-full rounded-full border pr-6 pl-13 text-base shadow-xs outline-none focus-visible:ring-[3px]"
          />
        </form>
      </Band>
      <div className={PAGE}>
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
      </div>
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
