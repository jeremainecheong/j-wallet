"use client";

import { ChevronDownIcon } from "@/components/icons";
import { timed, type Step } from "@/lib/demo/trip";
import { cn } from "@/lib/utils";

// Every step on the clock it really had, in two halves: what somebody waited for, and what went on without them. Each has its own scale.
export function Clockwork({ steps, at, go }: { steps: Step[]; at: number; go: (to: number) => void }) {
  const numbered = steps.map((step, i) => ({ step, i }));
  const paid = steps.find(({ key }) => key === "booked");
  const halves = [
    { title: "Until it is paid", rows: numbered.filter(({ step }) => !step.after) },
    { title: "What follows by itself", rows: numbered.filter(({ step }) => step.after) },
  ].filter(({ rows }) => rows.length > 0);
  return (
    <section aria-labelledby="clock" className="mx-auto max-w-[84rem] px-5 pb-5">
      <details className="group/clock border-t border-white/12 pt-5">
      <summary className="focus-visible:ring-gold/60 flex cursor-pointer list-none items-center justify-between gap-5 rounded-lg outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
        <h2 id="clock" className="text-lg font-medium">
          {paid ? `Paid in ${timed(paid.at + paid.took)}, step by step` : "Step by step"}
        </h2>
        <ChevronDownIcon className="size-5 shrink-0 transition-transform group-open/clock:rotate-180 motion-reduce:transition-none" />
      </summary>
      <p className="text-vault-muted max-w-xl pt-4 text-pretty">
        The map plays it slowly enough to read. This is how long it really took on this page’s own server, without the trip over the internet.
      </p>
      <div className="mt-10 grid gap-x-16 gap-y-12 lg:grid-cols-2">
        {halves.map(({ title, rows }) => {
          const from = Math.min(...rows.map(({ step }) => step.at));
          const to = Math.max(...rows.map(({ step }) => step.at + step.took));
          const share = (ms: number) => `${((ms - from) / Math.max(to - from, 1)) * 100}%`;
          return (
            <div key={title}>
              <h3 className="flex items-baseline justify-between gap-4 border-b border-white/25 pb-3 font-medium">
                {title}
                <span className="text-vault-muted tabular text-sm font-normal">
                  {timed(from)} to {timed(to)}
                </span>
              </h3>
              <ol>
                {rows.map(({ step, i }) => (
                  <li key={step.key} className="border-b border-white/10">
                    <button type="button" aria-current={i === at ? "step" : undefined} onClick={() => go(i)} className="group focus-visible:ring-gold/60 block w-full rounded-md py-2.5 text-left outline-none focus-visible:ring-[3px]">
                      <span className="flex items-baseline justify-between gap-4 text-[0.95rem]">
                        <span className={cn("transition-colors", i === at ? "font-medium" : "text-vault-muted group-hover:text-vault-foreground")}>{step.title}</span>
                        <span className="text-vault-muted tabular shrink-0 text-sm">{step.took > 0 ? `took ${timed(step.took)}` : `at ${timed(step.at)}`}</span>
                      </span>
                      <span aria-hidden className="relative mt-2 block h-1.5">
                        <span className="absolute inset-x-0 top-1/2 h-px bg-white/12" />
                        <span className={cn("absolute inset-y-0 min-w-1.5 rounded-full transition-colors", i === at ? "bg-white" : "bg-white/45 group-hover:bg-white/70")} style={{ left: `min(${share(step.at)}, 100% - 0.375rem)`, width: `${(step.took / Math.max(to - from, 1)) * 100}%` }} />
                      </span>
                    </button>
                  </li>
                ))}
              </ol>
            </div>
          );
        })}
      </div>
      </details>
    </section>
  );
}
