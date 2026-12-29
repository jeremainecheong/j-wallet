import type { Metadata } from "next";
import { AskUs } from "@/components/help/AskUs";
import { ArticleLink, HelpSearch } from "@/components/help/HelpSearch";
import { ARTICLES, type Audience, AUDIENCES, sections } from "@/lib/help/articles";
import { entry } from "@/lib/help/search";

export const metadata: Metadata = {
  title: "Help",
  description: "Answers about paying, refunds, your wallet and running a shop on jwallet, and a way to ask a person.",
};

export default function HelpPage() {
  return (
    <>
      <h1 className="font-display rise-in text-[2.6rem] leading-[1.04] text-balance md:text-[4.25rem]">How can we help?</h1>
      <HelpSearch entries={ARTICLES.map(entry)}>
        {(Object.keys(AUDIENCES) as Audience[]).map((audience) => (
          <section key={audience} id={audience} className="mt-16 scroll-mt-6 md:mt-20">
            <h2 className="font-display text-[1.75rem] leading-tight md:text-[2.15rem]">{AUDIENCES[audience]}</h2>
            <div className="mt-6 space-y-10">
              {sections(audience).map(([title, articles]) => (
                <div key={title} className="grid gap-x-10 border-t pt-5 md:grid-cols-[12rem_1fr]">
                  <h3 className="text-muted-foreground py-1 text-sm font-medium md:pt-4">{title}</h3>
                  <ul className="grid gap-x-10 sm:grid-cols-2">
                    {articles.map((one) => (
                      <li key={one.slug}>
                        <ArticleLink {...one} />
                      </li>
                    ))}
                  </ul>
                </div>
              ))}
            </div>
          </section>
        ))}
      </HelpSearch>
      <AskUs />
    </>
  );
}
