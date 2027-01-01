import { Body } from "@/components/help/Body";
import { PAGE } from "@/components/site/page";
import { PictureTop } from "@/components/site/PictureTop";
import { PublicPage } from "@/components/site/PublicPage";
import { slugify } from "@/lib/docs/slug";
import type { LegalDocument } from "@/lib/legal/documents";
import { RETENTION } from "@/lib/legal/retention";
import { cn } from "@/lib/utils";

/** One of the documents. picture: a photograph behind its title. facts: what matters most, in front of the text. */
export function LegalPage({ document, picture, facts }: { document: LegalDocument; picture?: { src: string; near?: string }; facts?: string[] }) {
  const sections = [...document.body, ...(document.afterRetention ?? [])].flatMap((block) => (typeof block === "object" && "heading" in block ? [block.heading] : []));
  const title = (
    <>
      <h1 className="font-display text-[2.75rem] leading-[0.92] text-balance md:text-[4.5rem]">{document.title}</h1>
      <p className={cn("mt-4 max-w-xl text-lg text-pretty md:mt-5 md:text-xl", picture ? "md:w-[46%]" : "text-muted-foreground")}>{document.summary}</p>
    </>
  );
  return (
    <PublicPage over={picture && "band"}>
      {picture ? (
        <PictureTop {...picture} className="md:min-h-[27.5rem] md:pb-16">
          {title}
        </PictureTop>
      ) : (
        <div className={cn(PAGE, "pt-10 md:pt-16")}>{title}</div>
      )}
      <div className={PAGE}>
        {facts && (
          <ul className="mt-10 grid gap-x-12 gap-y-6 md:mt-16 md:grid-cols-3">
            {facts.map((fact) => (
              <li key={fact} className="font-display text-[1.35rem] leading-[1.1] text-pretty">
                {fact}
              </li>
            ))}
          </ul>
        )}
        <div className="mt-12 md:mt-20 lg:grid lg:grid-cols-[13rem_minmax(0,42.5rem)] lg:gap-x-20">
          <nav aria-label="On this page" className="sticky top-24 self-start max-lg:hidden">
            <ul className="-ml-3 space-y-0.5">
              {sections.map((heading) => (
                <li key={heading}>
                  <a href={`#${slugify(heading)}`} className="text-muted-foreground hover:bg-accent hover:text-foreground flex min-h-10 items-center rounded-full px-3 text-[0.95rem] transition-colors">
                    {heading}
                  </a>
                </li>
              ))}
            </ul>
          </nav>
          <div>
            <Draft />
            <article className="mt-10">
              <Body blocks={document.body} />
              {document.afterRetention && (
                <>
                  <Retention />
                  <Body blocks={document.afterRetention} />
                </>
              )}
            </article>
            <p className="text-muted-foreground mt-14 text-sm">Last changed on {document.updated}.</p>
          </div>
        </div>
      </div>
    </PublicPage>
  );
}

function Draft() {
  return (
    <aside className="rounded-[1.25rem] bg-[#f7e8ae] p-6 text-[#161a17]" aria-label="This is a draft">
      <p className="text-lg font-semibold tracking-tight">Draft, needs a lawyer</p>
      <p className="mt-1.5 text-pretty">This was written for a demo and no lawyer has read it. It binds nobody. Before a real business uses it, a lawyer has to check and complete it.</p>
    </aside>
  );
}

function Retention() {
  return (
    <table className="my-6 w-full text-left">
      <thead className="text-muted-foreground border-b text-sm">
        <tr>
          <th className="py-2 pr-6 font-medium">What</th>
          <th className="py-2 font-medium whitespace-nowrap">Kept for</th>
        </tr>
      </thead>
      <tbody>
        {RETENTION.map(({ what, keep }) => (
          <tr key={what} className="border-b align-top">
            <td className="py-4 pr-6 text-pretty">{what}</td>
            <td className="tabular py-4 font-medium whitespace-nowrap">{keep}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
