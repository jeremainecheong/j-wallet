import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Doors } from "@/components/demo/Doors";
import { LogoMark, Wordmark } from "@/components/shell/Logo";
import { demoEnabled } from "@/lib/demo/config";

export const metadata: Metadata = { title: "Demo", robots: { index: false } };

export default function DemoPage() {
  if (!demoEnabled) notFound();
  return (
    <div className="bg-vault text-vault-foreground min-h-dvh">
      <header className="mx-auto flex h-18 max-w-6xl items-center px-5">
        <Link href="/" className="flex items-center gap-2.5">
          <span className="sr-only">jwallet home</span>
          <LogoMark className="size-9" />
          <Wordmark className="text-[1.3rem]" />
        </Link>
      </header>
      <main className="mx-auto max-w-6xl px-5 pt-8 pb-12 md:pt-14">
        <div className="text-center">
          <h1 className="font-display rise-in text-[2.4rem] leading-[1.06] text-balance md:text-[3.75rem]">
            One payment, <em className="text-foil">three sides.</em>
          </h1>
          <p className="text-vault-muted rise-in mx-auto mt-5 max-w-lg text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            Fourteen shops and fifty-three customers, six months in. Pick someone and look around.
          </p>
        </div>
        <Doors />
      </main>
    </div>
  );
}
