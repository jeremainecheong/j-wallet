import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Begin, Clear } from "@/components/demo/Begin";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Across, Drawing, Rosette, Seals, Trip } from "@/components/demo/drawings";
import { More } from "@/components/demo/More";
import { demoEnabled } from "@/lib/demo/config";
import { ACTS, startOf, type Act } from "@/lib/demo/path";

export const metadata: Metadata = { title: "Demo", robots: { index: false } };

const DRAWINGS: Record<Act, React.ReactNode> = { pay: <Trip />, rush: <Rosette />, cheat: <Seals />, move: <Across /> };

export default function DemoPage() {
  if (!demoEnabled) notFound();
  return (
    <div className="text-vault-foreground min-h-dvh bg-[var(--vault)]" style={{ backgroundImage: "radial-gradient(56rem 30rem at 50% 0, oklch(1 0 0 / 0.08), transparent 70%)" }}>
      <DemoHeader way={false} />
      <main className="mx-auto max-w-6xl px-5 pt-8 pb-20 md:pt-16 md:pb-28">
        <div className="text-center">
          <h1 className="font-display rise-in mx-auto max-w-3xl text-[2.6rem] leading-[1.04] text-balance md:text-[4.25rem]">
            <span className="block">Press Pay.</span> <em className="text-foil">See what happens.</em>
          </h1>
          <p className="text-vault-muted rise-in mx-auto mt-5 max-w-lg text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            jwallet is a wallet for customers and a till for shops. Try the part you never see: what keeps the money right.
          </p>
        </div>
        <div className="rise-in mt-8" style={{ "--i": 2 } as React.CSSProperties}>
          <Begin />
        </div>
        <ol className="rise-in mt-8 grid grid-cols-2 gap-x-5 border-t border-white/12 md:mt-14 lg:grid-cols-4 lg:gap-x-10" style={{ "--i": 3 } as React.CSSProperties}>
          {ACTS.map(({ slug, name, says }, i) => (
            <li key={slug}>
              <Link href={startOf(slug)} className="group focus-visible:ring-gold/60 block h-full rounded-lg pt-5 pb-7 outline-none focus-visible:ring-[3px]">
                <span className="flex items-start justify-between">
                  <Drawing className="size-14 text-white/75 transition-colors group-hover:text-white md:size-18">{DRAWINGS[slug]}</Drawing>
                  <span className="text-vault-muted tabular text-sm">{i + 1}</span>
                </span>
                <span className="mt-4 block leading-snug font-medium text-balance md:text-lg">{name}</span>
                <span className="text-vault-muted mt-1 block text-[0.95rem] leading-snug text-pretty">{says}</span>
              </Link>
            </li>
          ))}
        </ol>
        <div className="mt-14 md:mt-24">
          <More title="Or look around by yourself" />
        </div>
      </main>
      <footer className="border-t border-white/12">
        <div className="text-vault-muted mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-4 px-5 py-8 text-sm">
          <p>Everyone and everything here is invented. No real money moves.</p>
          <Clear />
        </div>
      </footer>
    </div>
  );
}
