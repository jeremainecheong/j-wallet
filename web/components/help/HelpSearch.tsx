"use client";

import Link from "next/link";
import { useDeferredValue, useState } from "react";
import { Search } from "@/components/icons";
import { PAGE } from "@/components/site/page";
import { PictureTop } from "@/components/site/PictureTop";
import { type Entry, searchHelp } from "@/lib/help/search";

/** The question and its box on the picture, and the help centre below, which gives way to what was found. */
export function HelpSearch({ entries, title, children }: { entries: Entry[]; title: string; children: React.ReactNode }) {
  const [query, setQuery] = useState("");
  const asked = useDeferredValue(query.trim());
  const found = searchHelp(entries, asked);
  return (
    <>
      <PictureTop src="/art/photos/help-desk.webp" near="max-md:origin-[100%_62%] max-md:scale-[1.35] max-md:object-[82%_50%]" className="md:min-h-[28.5rem] md:pt-28 md:pb-16">
        <h1 className="font-display rise-in text-[2.75rem] leading-[1.02] text-balance md:max-w-[8ch] md:text-[4.5rem]">{title}</h1>
        <form role="search" className="relative mt-7 md:mt-9 md:w-[min(42%,30rem)]" onSubmit={(event) => event.preventDefault()}>
          <Search className="pointer-events-none absolute top-1/2 left-6 size-5 -translate-y-1/2 text-[#59605a]" aria-hidden />
          <input
            type="search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            aria-label="Search for help"
            placeholder="Where is my refund?"
            enterKeyHint="search"
            autoComplete="off"
            className="focus-visible:border-ring focus-visible:ring-ring/50 h-16 w-full rounded-full border border-[#7e857f] bg-[#fff] pr-6 pl-14 text-lg text-[#161a17] outline-none placeholder:text-[#59605a] focus-visible:ring-[3px] md:border-transparent"
          />
        </form>
      </PictureTop>
      <div className={PAGE}>
        <div role="status" className="sr-only">
          {asked && (found.length === 1 ? "1 answer found" : `${found.length} answers found`)}
        </div>
        {asked ? (
          <section aria-label="Answers" className="mt-10 max-w-3xl md:mt-14">
            {found.length > 0 ? (
              <ul className="divide-y border-y">
                {found.map((one) => (
                  <li key={one.slug}>
                    <ArticleLink {...one} />
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-muted-foreground max-w-prose text-lg text-pretty">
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
    <Link href={`/help/${slug}`} className="group block py-5 outline-none">
      <span className="text-lg font-medium underline-offset-4 group-hover:underline group-focus-visible:underline">{title}</span>
      <span className="text-muted-foreground mt-0.5 block text-pretty">{summary}</span>
    </Link>
  );
}
