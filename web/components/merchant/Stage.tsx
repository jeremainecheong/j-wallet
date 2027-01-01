import { cn } from "@/lib/utils";

const QUIET = "text-[var(--quiet,var(--muted-foreground))]";
export const AMOUNT = "tabular mt-2 text-[2.75rem] leading-none font-semibold tracking-[-0.045em] big-text:text-[12vw] md:text-[3.5rem]";

/** The one block a page about money has: navy, with the figure the page is for. */
export function Stage({ className, ...props }: React.ComponentProps<"section">) {
  return <section {...props} className={cn("bg-vault rise-in relative isolate overflow-hidden rounded-[1.75rem] [--quiet:var(--vault-muted)] max-sm:-mx-1", className)} />;
}

/** The figure of a page that is a tool. It stands on white between two lines, so that navy means money coming in. */
export function Tally({ className, ...props }: React.ComponentProps<"section">) {
  return <section {...props} className={cn("rise-in grid gap-x-14 gap-y-8 border-y py-8 md:grid-cols-[1.25fr_1fr] md:items-end", className)} />;
}

/** What a page is about, in one figure. value: text, or a figure that rolls (give it AMOUNT). */
export function Headline({ label, value, note, as: Label = "h2", testId }: { label: React.ReactNode; value: React.ReactNode; note?: React.ReactNode; as?: "h1" | "h2"; testId?: string }) {
  return (
    <div className="min-w-0">
      <Label className={cn(QUIET, "text-sm")}>{label}</Label>
      {typeof value === "string" ? (
        <p className={AMOUNT} data-testid={testId}>
          {value}
        </p>
      ) : (
        value
      )}
      {note && <p className={cn(QUIET, "mt-3 max-w-md text-sm text-pretty")}>{note}</p>}
    </div>
  );
}

/** The smaller figures at the foot of the block. Two in a row on a phone, and a last row is always full. */
export function Figures({ className, ...props }: React.ComponentProps<"dl">) {
  return <dl {...props} className={cn("flex flex-wrap gap-px border-t border-white/12 bg-white/12", className)} />;
}

export function Figure({ label, value, note, ...props }: { label: React.ReactNode; value: string; note?: string | null } & React.ComponentProps<"div">) {
  return (
    <div {...props} className="min-w-0 grow basis-40 bg-(--vault) px-6 py-5 md:px-8">
      <dt className="text-vault-muted text-sm">{label}</dt>
      <dd className="tabular mt-1 text-xl font-semibold tracking-tight sm:text-2xl">{value}</dd>
      {note && <dd className="text-vault-muted mt-0.5 text-xs text-pretty">{note}</dd>}
    </div>
  );
}
