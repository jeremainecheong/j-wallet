import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Doors } from "@/components/demo/Doors";
import { More } from "@/components/demo/More";
import { demoEnabled } from "@/lib/demo/config";

export const metadata: Metadata = { title: "Demo", robots: { index: false } };

export default function DemoPage() {
  if (!demoEnabled) notFound();
  return (
    <div className="bg-vault text-vault-foreground min-h-dvh">
      <DemoHeader way={false} />
      <main className="mx-auto max-w-6xl px-5 pt-8 pb-20 md:pt-14 md:pb-28">
        <div className="text-center">
          <h1 className="font-display rise-in text-[2.4rem] leading-[1.06] text-balance md:text-[3.75rem]">
            One sale, <em className="text-foil">three sides.</em>
          </h1>
          <p className="text-vault-muted rise-in mx-auto mt-5 max-w-lg text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            Pay as the customer. Then see the same sale as the shop, and as the back office that keeps the books.
          </p>
        </div>
        <Doors />
        <More />
      </main>
      <footer className="border-t border-white/12">
        <p className="text-vault-muted mx-auto max-w-6xl px-5 py-8 text-sm">Everyone and everything here is invented. No real money moves.</p>
      </footer>
    </div>
  );
}
