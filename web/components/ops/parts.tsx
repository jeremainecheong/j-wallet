import Link from "next/link";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { AlertCircle, ChevronLeft } from "@/components/icons";
import { FILTER } from "@/components/merchant/filter";
import { Afresh } from "@/components/shell/Afresh";
import { BackLink } from "@/components/shell/BackTo";
import { StatusBadge } from "@/components/StatusBadge";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { OpsApiError, OpsSignInRequired } from "@/lib/ops/client";
import { humanize } from "@/lib/ops/format";
import { cn } from "@/lib/utils";

export function DataError({ error }: { error: unknown }) {
  if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
  const message = error instanceof OpsApiError ? error.message : "Unexpected error while loading ops data.";
  if (!(error instanceof OpsApiError)) console.error(error);
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle>Could not load this view.</AlertTitle>
      <AlertDescription>{message}</AlertDescription>
    </Alert>
  );
}

/** From one thing to the list it is in. */
export function Back({ href, children }: { href: string; children: string }) {
  return (
    <p className="mb-5">
      <BackLink href={href} className="inline-flex items-center gap-1 text-sm font-medium">
        <ChevronLeft className="size-4" aria-hidden /> {children}
      </BackLink>
    </p>
  );
}

/** The top of a staff page: what it is for, and beside it how much is waiting there. */
export function OpsHead({ title, waiting, children }: { title: React.ReactNode; waiting?: React.ReactNode; children?: React.ReactNode }) {
  return (
    <header className="grid items-start gap-x-14 gap-y-7 md:grid-cols-[minmax(0,1fr)_auto]">
      <div className="min-w-0">
        <h1 className="font-display text-3xl leading-[0.95] break-words md:text-[2.25rem]">{title}</h1>
        {children && <div className="text-muted-foreground mt-3 max-w-2xl text-[0.95rem] text-pretty">{children}</div>}
      </div>
      {waiting && <Suspense fallback={<Skeleton className="h-16 w-56 rounded-[1.25rem]" />}>{waiting}</Suspense>}
    </header>
  );
}

/** One question, review or dispute: the facts on the left, and what to do about it on the right, always in view. */
export function FactsAndDecision({ decision, label, first, children }: { decision: React.ReactNode; label: string; /** Read before deciding, so on a phone it comes before the decision too. */ first: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="grid items-start gap-x-14 gap-y-10 xl:grid-cols-[minmax(0,1fr)_24rem]">
      <div className="min-w-0 space-y-10">{first}</div>
      <aside aria-label={label} className="min-w-0 space-y-6 max-xl:border-t max-xl:pt-7 xl:sticky xl:top-8 xl:col-start-2 xl:row-span-2 xl:row-start-1 xl:border-l xl:pt-7 xl:pl-9">
        {decision}
      </aside>
      <div className="min-w-0 space-y-10">{children}</div>
    </div>
  );
}

/** What needs a person, in the largest words on the page, on the same line as its title. bad: money or a promise is at stake. */
export function Waiting({ note, bad = false, children }: { note?: React.ReactNode; bad?: boolean; children: React.ReactNode }) {
  return (
    <div className="md:-mt-4 md:text-right">
      <p className={cn("font-display tabular text-[2.75rem] leading-none big-text:text-[12vw] md:text-[3.5rem]", bad && "text-destructive")}>{children}</p>
      {note && <p className="text-muted-foreground mt-3 text-sm">{note}</p>}
    </div>
  );
}

/** The views of a list, above it. */
export function Tabs({ label, items }: { label: string; items: { href: string; label: string; on: boolean; count?: number; stay?: boolean }[] }) {
  return (
    <nav aria-label={label} className="-mx-1 flex gap-1 overflow-x-auto px-1 py-1 big-text:flex-wrap">
      {items.map((item) => (
        <Link key={item.href} href={item.href} scroll={!item.stay} aria-current={item.on ? "page" : undefined} className={FILTER}>
          {item.label}
          {!!item.count && <span className="tabular text-muted-foreground">{item.count}</span>}
        </Link>
      ))}
    </nav>
  );
}

/** A few plain figures in one line between two rules. */
export function Figures({ label, rows }: { label: string; rows: (readonly [label: string, value: string])[] }) {
  return (
    <section aria-label={label} className="border-y py-6">
      <dl className="grid grid-cols-2 gap-x-6 gap-y-5 md:grid-flow-col md:grid-cols-none md:auto-cols-fr">
        {rows.map(([name, value]) => (
          <div key={name}>
            <dt className="text-muted-foreground text-sm">{name}</dt>
            <dd className="font-figure mt-1 text-xl">{value}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}

/** What a staff page has to ask for first. */
export function Loaded({ children }: { children: React.ReactNode }) {
  return (
    <Suspense fallback={<Loading />}>
      <Afresh>{children}</Afresh>
    </Suspense>
  );
}

function Loading() {
  return (
    <div className="space-y-px" aria-busy="true" aria-label="Loading">
      {Array.from({ length: 6 }, (_, i) => (
        <Skeleton key={i} className="h-11 rounded-none first:rounded-t-[0.875rem] last:rounded-b-[0.875rem]" />
      ))}
    </div>
  );
}

type Tone = "ok" | "warn" | "bad" | "neutral";
const toneVariant = { ok: "success", warn: "warning", bad: "destructive", neutral: "secondary" } as const;

export function Pill({ tone = "neutral", children }: { tone?: Tone; children: React.ReactNode }) {
  return <Badge variant={toneVariant[tone]}>{children}</Badge>;
}

export function StatusPill({ status }: { status: string }) {
  return <StatusBadge status={status} label={humanize(status)} />;
}

export function JsonDetails({ value, label = "Details", className }: { value: unknown; label?: string; className?: string }) {
  if (value === null || value === undefined) return <span className="text-muted-foreground">—</span>;
  return (
    <details className={cn("group text-sm", className)}>
      <summary className="text-primary cursor-pointer select-none hover:underline">{label}</summary>
      <pre className="bg-accent/50 mt-2 max-h-80 overflow-auto rounded-[0.875rem] p-4 font-mono text-xs">{JSON.stringify(value, null, 2)}</pre>
    </details>
  );
}

export function Empty({ children }: { children: React.ReactNode }) {
  return <p className="text-muted-foreground py-6 text-sm">{children}</p>;
}
