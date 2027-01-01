import type { Metadata } from "next";
import Link from "next/link";
import { AskUs } from "@/components/help/AskUs";
import { HelpSearch } from "@/components/help/HelpSearch";
import { ArrowRight } from "@/components/icons";
import { Afresh } from "@/components/shell/Afresh";
import { PAGE } from "@/components/site/page";
import { PublicPage } from "@/components/site/PublicPage";
import { type Article, article, ARTICLES, type Audience, AUDIENCES, sections } from "@/lib/help/articles";
import { entry } from "@/lib/help/search";
import { cn } from "@/lib/utils";

export const metadata: Metadata = {
  title: "Help",
  description: "Answers about paying, refunds, your wallet and running a shop on jwallet, and a way to ask a person.",
};

// What people ask most, in front of everything else.
const COMMON = ["refunds", "payment-failed", "sign-in-code", "rewards", "fees", "take-first-payment"].map((slug) => article(slug)).filter((one): one is Article => Boolean(one));

export default function HelpPage() {
  return (
    <PublicPage over="band">
      <Afresh>
        <HelpSearch title="How can we help?" entries={ARTICLES.map(entry)} common={COMMON.slice(0, 4).map((one) => one.slug)}>
          <ul aria-label="Asked most" className="mt-8 divide-y md:mt-14">
            {COMMON.map((one) => (
              <li key={one.slug}>
                <Link href={`/help/${one.slug}`} className="group grid grid-cols-[1fr_auto] items-center gap-x-6 gap-y-1 py-5 outline-none md:grid-cols-[1.1fr_1fr_auto] md:py-7">
                  <span className="font-display text-[1.35rem] leading-[1.02] text-balance underline-offset-[0.2em] group-hover:underline group-focus-visible:underline md:text-[1.75rem]">{one.title}</span>
                  <span className="text-muted-foreground text-pretty max-md:col-start-1">{one.summary}</span>
                  <ArrowRight className="size-5 transition-transform group-hover:translate-x-1 max-md:col-start-2 max-md:row-span-2 max-md:row-start-1 motion-reduce:transition-none md:size-6" aria-hidden />
                </Link>
              </li>
            ))}
          </ul>
          <div className="mt-16 grid gap-x-16 gap-y-16 md:mt-24 md:grid-cols-2 lg:grid-cols-3">
            {(Object.keys(AUDIENCES) as Audience[]).map((audience) => (
              <section key={audience} id={audience} aria-labelledby={`${audience}-title`} className={cn("scroll-mt-24", audience === "customers" && "lg:col-span-2")}>
                <h2 id={`${audience}-title`} className="font-display text-[2rem] leading-[1.02] md:text-[2.5rem]">
                  {AUDIENCES[audience]}
                </h2>
                <div className={cn("mt-7 md:mt-9", audience === "customers" && "gap-x-16 lg:columns-2")}>
                  {sections(audience).map(([title, articles]) => (
                    <div key={title} className="break-inside-avoid pb-8">
                      <h3 className="text-lg font-semibold tracking-tight">{title}</h3>
                      <ul className="mt-1">
                        {articles.map((one) => (
                          <li key={one.slug}>
                            <Link href={`/help/${one.slug}`} className="text-foreground/80 hover:text-foreground flex min-h-11 items-center py-1.5 underline-offset-4 hover:underline md:min-h-10">
                              {one.title}
                            </Link>
                          </li>
                        ))}
                      </ul>
                    </div>
                  ))}
                </div>
              </section>
            ))}
          </div>
        </HelpSearch>
      </Afresh>
      <div className={PAGE}>
        <AskUs />
      </div>
    </PublicPage>
  );
}
