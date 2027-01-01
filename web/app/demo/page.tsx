import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Begin, Clear } from "@/components/demo/Begin";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Across, Drawing, Rosette, Seals, Trip } from "@/components/demo/drawings";
import { More } from "@/components/demo/More";
import { LogoSymbol } from "@/components/shell/Logo";
import { demoEnabled } from "@/lib/demo/config";
import { ACTS, startOf, type Act } from "@/lib/demo/path";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Demo", robots: { index: false } };

const DRAWINGS: Record<Act, React.ReactNode> = { pay: <Trip />, rush: <Rosette />, cheat: <Seals />, move: <Across /> };

// The four things to do are cards out of the wallet, each of its own stock.
const STOCK: Record<Act, string> = {
  pay: "bg-[#f59db4] text-[#3a0519]",
  rush: "bg-[#f8ebe0] text-[#5f0c27]",
  cheat: "bg-[#2a0310] text-[#f9c3d0]",
  move: "bg-[#c23a66] text-white",
};

export default function DemoPage() {
  if (!demoEnabled) notFound();
  return (
    <div className="bg-stage min-h-dvh">
      <main>
        <div className="bg-brand seam">
          <DemoHeader way={false} />
          <div className="mx-auto grid max-w-6xl gap-x-14 gap-y-8 px-5 pt-10 pb-16 md:pt-16 md:pb-24 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.04fr)] lg:items-center lg:pt-14">
            <div>
              <h1 className="font-display rise-in text-[2.8rem] leading-[1.02] md:text-[4.25rem]">
                <span className="block">Press Pay.</span> <em className="text-foil">See what happens.</em>
              </h1>
              <p className="rise-in mt-5 max-w-lg text-lg text-pretty text-white/80" style={{ "--i": 1 } as React.CSSProperties}>
                jwallet is a wallet for customers and a till for shops. Try the part you never see: what keeps the money right.
              </p>
              <div className="rise-in mt-8" style={{ "--i": 2 } as React.CSSProperties}>
                <Begin />
              </div>
            </div>
            <ol className="grid grid-cols-2 gap-x-4 gap-y-7 md:gap-x-5">
              {ACTS.map(({ slug, name, says }, i) => (
                <li key={slug} className="rise-in" style={{ "--i": i + 3 } as React.CSSProperties}>
                  <Link href={startOf(slug)} className="group focus-visible:ring-gold/60 block rounded-2xl outline-none focus-visible:ring-[3px]">
                    <span className={cn("relative block aspect-[1.3] overflow-hidden rounded-2xl p-4 shadow-[0_24px_40px_-18px_#12020699,inset_0_1px_#ffffff59] transition-transform duration-300 ease-out group-hover:-translate-y-2 motion-reduce:transition-none sm:aspect-[1.586] md:p-5", STOCK[slug])}>
                      <span className="flex items-start justify-between">
                        <LogoSymbol className="size-6 md:size-7" />
                        <span className="tabular text-sm font-medium">{i + 1}</span>
                      </span>
                      <Drawing className="absolute right-3 bottom-3 size-[30%] max-w-24 sm:size-[36%] opacity-80 sm:right-4 sm:bottom-4">{DRAWINGS[slug]}</Drawing>
                      <span className="absolute bottom-4 left-4 w-[52%] leading-tight font-semibold text-balance md:bottom-5 md:left-5 md:text-lg md:leading-tight">{name}</span>
                    </span>
                    <span className="mt-3 block px-1 text-[0.95rem] leading-snug text-pretty text-white/80">{says}</span>
                  </Link>
                </li>
              ))}
            </ol>
          </div>
        </div>
        <div className="mx-auto max-w-6xl px-5 pt-14 pb-20 md:pt-20 md:pb-28">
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
