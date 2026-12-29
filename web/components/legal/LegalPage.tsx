import { Body } from "@/components/help/Body";
import { AlertCircle } from "@/components/icons";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import type { LegalDocument } from "@/lib/legal/documents";
import { RETENTION } from "@/lib/legal/retention";

export function LegalPage({ document }: { document: LegalDocument }) {
  return (
    <div className="flex min-h-dvh flex-col">
      <PublicHeader />
      <main className="mx-auto w-full max-w-5xl flex-1 px-5 pt-8 pb-20 md:pt-16 md:pb-28">
        <h1 className="font-display text-[2.4rem] leading-[1.06] text-balance md:text-[3.5rem]">{document.title}</h1>
        <p className="text-muted-foreground mt-4 max-w-2xl text-lg text-pretty">{document.summary}</p>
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
      </main>
      <PublicFooter />
    </div>
  );
}

function Draft() {
  return (
    <aside className="surface mt-8 flex max-w-2xl gap-4 p-5" aria-label="This is a draft">
      <AlertCircle className="mt-0.5 size-5 shrink-0" aria-hidden />
      <div>
        <p className="font-semibold">Draft, needs a lawyer</p>
        <p className="text-muted-foreground mt-1 text-sm text-pretty">
          This was written for a demo and no lawyer has read it. It binds nobody. Before a real business uses it, a lawyer has to
          check and complete it.
        </p>
      </div>
    </aside>
  );
}

function Retention() {
  return (
    <table className="my-6 w-full max-w-2xl text-left">
      <thead className="text-muted-foreground border-b text-sm">
        <tr>
          <th className="py-2 pr-6 font-medium">What</th>
          <th className="py-2 font-medium whitespace-nowrap">Kept for</th>
        </tr>
      </thead>
      <tbody>
        {RETENTION.map(({ what, keep }) => (
          <tr key={what} className="border-b align-top">
            <td className="py-3 pr-6 text-pretty">{what}</td>
            <td className="tabular py-3 font-medium whitespace-nowrap">{keep}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
