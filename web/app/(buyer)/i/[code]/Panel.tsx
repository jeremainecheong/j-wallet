import { cn } from "@/lib/utils";

// The one figure or word that matters, and what can be done about it. It lies on the same ground as the paper beside it.
export function Panel({ title, headline, lead, late = false, children }: { title: string; headline: string; lead: React.ReactNode; late?: boolean; children?: React.ReactNode }) {
  return (
    <section aria-labelledby="invoice-title" className="px-1 lg:pt-4">
      <h1 id="invoice-title" className="text-muted-foreground text-lg">
        {title}
      </h1>
      <p className={cn("tabular big-text:text-[11vw] mt-2 text-[3.25rem] leading-none font-[650] tracking-[-0.045em] break-words", headline.length > 10 ? "lg:text-[3rem]" : "lg:text-[4rem]")}>{headline}</p>
      <p className="mt-4 text-lg text-pretty">
        {late && <span className="text-destructive font-semibold">Overdue. </span>}
        {lead}
      </p>
      {children && <div className="mt-7">{children}</div>}
    </section>
  );
}
