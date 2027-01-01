import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ViewTransition } from "react";
import { Begin, Clear } from "@/components/demo/Begin";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { GROUND } from "@/components/demo/ground";
import { More } from "@/components/demo/More";
import { Thing } from "@/components/demo/Thing";
import { Headline } from "@/components/home/Headline";
import { Page } from "@/components/motion/Page";
import { demoEnabled } from "@/lib/demo/config";
import { ACTS, startOf } from "@/lib/demo/path";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Demo", robots: { index: false } };

const WIDE = "mx-auto w-full max-w-7xl px-5";

export default function DemoPage() {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="flex min-h-dvh flex-col">
        <DemoHeader way={false} wide />
        <main className="flex-1">
          <div className={cn(WIDE, "flex flex-col gap-x-10 gap-y-6 pt-6 pb-7 md:pt-12 md:pb-10 lg:flex-row lg:items-end lg:justify-between")}>
            <div className="text-[clamp(2.75rem,12.6vw,3.4rem)] md:text-[5.75rem]">
              <Headline lines={["Press Pay.", "See what happens."]} />
            </div>
            <div className="rise-in lg:w-[22.5rem] lg:shrink-0 lg:pb-2" style={{ "--i": 1 } as React.CSSProperties}>
              <p className="mb-6 max-w-md text-lg text-pretty">Pay for real with pretend money, then try to break it.</p>
              <Begin />
            </div>
          </div>
          <ol className="mx-auto grid w-full max-w-7xl grid-cols-2 big-text:grid-cols-1 gap-2.5 px-3 md:gap-3.5 md:px-5 lg:grid-cols-[1.25fr_1fr_1fr_1fr]">
            {ACTS.map(({ slug, name, says }, i) => (
              <li key={slug} className="rise-in grid" style={{ "--i": i + 2 } as React.CSSProperties}>
                <ViewTransition name={`stage-${slug}`} share="grow" default="none">
                  <Link
                    href={startOf(slug)}
                    className={cn(
                      "focus-visible:ring-ring/70 relative flex flex-col justify-between gap-3 overflow-x-clip rounded-[1.75rem] p-4 big-text:gap-4 outline-none focus-visible:ring-[3px] focus-visible:ring-offset-2 md:min-h-[28rem] md:p-6.5",
                      GROUND[slug],
                    )}
                  >
                    <span className="tabular absolute text-lg font-semibold big-text:static">{i + 1}</span>
                    <ViewTransition name={`thing-${slug}`} share="morph" default="none">
                      <Thing act={slug} className={cn("big-text:hidden -mx-1 md:-mt-2", i ? "md:-mx-4" : "md:mx-auto md:w-[20rem]")} />
                    </ViewTransition>
                    <span>
                      <span className="font-display block text-[1.35rem] leading-[0.94] text-balance md:text-[2.15rem]">{name}</span>
                      <span className="mt-1.5 block text-[0.95rem] leading-snug text-pretty md:mt-2.5 md:text-base">{says}</span>
                    </span>
                  </Link>
                </ViewTransition>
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
    </Page>
  );
}
