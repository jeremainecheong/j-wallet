import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Begin, Clear } from "@/components/demo/Begin";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Across, Drawing, Rosette, Seals, Trip } from "@/components/demo/drawings";
import { GROUND } from "@/components/demo/ground";
import { More } from "@/components/demo/More";
import { demoEnabled } from "@/lib/demo/config";
import { ACTS, startOf, type Act } from "@/lib/demo/path";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Demo", robots: { index: false } };

const DRAWINGS: Record<Act, React.ReactNode> = { pay: <Trip />, rush: <Rosette />, cheat: <Seals />, move: <Across /> };

const WIDE = "mx-auto w-full max-w-7xl px-5";

export default function DemoPage() {
  if (!demoEnabled) notFound();
  return (
    <div className="flex min-h-dvh flex-col">
      <DemoHeader way={false} wide />
      <main className="flex-1">
        <div className={cn(WIDE, "flex flex-col gap-x-10 gap-y-6 pt-6 pb-7 md:pt-12 md:pb-10 lg:flex-row lg:items-end lg:justify-between")}>
          <h1 className="font-display rise-in text-[3.1rem] leading-[0.98] tracking-[-0.04em] md:text-[5.75rem]">
            <span className="block">Press Pay.</span> See what happens.
          </h1>
          <div className="rise-in lg:w-[22.5rem] lg:shrink-0 lg:pb-2" style={{ "--i": 1 } as React.CSSProperties}>
            <p className="mb-6 max-w-md text-lg text-pretty">Pay for real with pretend money, then try to break it.</p>
            <Begin />
          </div>
        </div>
        <ol className="mx-auto grid w-full max-w-7xl grid-cols-2 big-text:grid-cols-1 gap-2.5 px-3 md:gap-3.5 md:px-5 lg:grid-cols-[1.25fr_1fr_1fr_1fr]">
          {ACTS.map(({ slug, name, says }, i) => (
            <li key={slug} className="rise-in grid" style={{ "--i": i + 2 } as React.CSSProperties}>
              <Link
                href={startOf(slug)}
                className={cn(
                  "focus-visible:ring-ring/70 flex min-h-[13.5rem] flex-col justify-between rounded-[1.75rem] p-4 big-text:min-h-0 big-text:gap-4 transition-transform duration-300 ease-out outline-none hover:-translate-y-1.5 focus-visible:ring-[3px] focus-visible:ring-offset-2 motion-reduce:transition-none md:min-h-[26.25rem] md:p-6.5",
                  GROUND[slug],
                )}
              >
                <span className="flex items-start justify-between">
                  <span className="tabular text-lg font-semibold">{i + 1}</span>
                  <Drawing className="size-[4.5rem] [--under:inherit] md:size-37 md:[&_*]:[stroke-width:2.5]">{DRAWINGS[slug]}</Drawing>
                </span>
                <span>
                  <span className="font-display block text-[1.35rem] leading-[1.04] text-balance md:text-[2.15rem]">{name}</span>
                  <span className="mt-1.5 block text-[0.95rem] leading-snug text-pretty md:mt-2.5 md:text-base">{says}</span>
                </span>
              </Link>
            </li>
          ))}
        </ol>
        <div className={cn(WIDE, "pt-16 pb-20 md:pt-24 md:pb-32")}>
          <More title="Or be somebody in the app" />
        </div>
      </main>
      <footer className="border-t">
        <div className={cn(WIDE, "text-muted-foreground flex flex-wrap items-center justify-between gap-4 py-8 text-sm")}>
          <p>Everyone and everything here is invented, the people in the photographs too. No real money moves.</p>
          <Clear />
        </div>
      </footer>
    </div>
  );
}
