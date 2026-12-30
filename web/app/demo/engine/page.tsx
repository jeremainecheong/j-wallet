import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Elsewhere } from "@/components/engine/Elsewhere";
import { Engine } from "@/components/engine/Engine";
import { LogoMark, Wordmark } from "@/components/shell/Logo";
import { Button } from "@/components/ui/button";
import { demoEnabled } from "@/lib/demo/config";

export const metadata: Metadata = {
  title: "The engine",
  description: "Fire hundreds of payments at a real ledger, make things go wrong, and watch the total hold.",
  robots: { index: false },
};

// For people who build things: the one public page that talks about how jwallet works inside.
export default function EnginePage() {
  if (!demoEnabled) notFound();
  return (
    <div
      className="text-vault-foreground min-h-dvh overflow-x-clip bg-[var(--vault)]"
      // One light, behind the ring. The engraving here is what the payments draw.
      style={{ backgroundImage: "radial-gradient(46rem 40rem at 68% 28rem, oklch(1 0 0 / 0.09), transparent 70%)" }}
    >
      <header className="mx-auto flex h-18 max-w-7xl items-center justify-between gap-4 px-5">
        <Link href="/" className="flex items-center gap-2.5">
          <span className="sr-only">jwallet home</span>
          <LogoMark className="size-9" />
          <Wordmark className="text-[1.3rem] max-[22rem]:hidden" />
        </Link>
        <nav aria-label="Main" className="flex items-center gap-1 text-[0.95rem]">
          <Link href="/docs" className="text-vault-muted hover:text-vault-foreground rounded-full px-3 py-2">
            Docs
          </Link>
          <Button asChild variant="vault">
            <Link href="/demo">See the demo</Link>
          </Button>
        </nav>
      </header>
      <main>
        <Engine>
          <section aria-labelledby="elsewhere" className="mx-auto max-w-7xl px-5 pb-24 md:pb-32">
            <h2 id="elsewhere" className="font-display max-w-2xl text-[2rem] leading-[1.08] text-balance md:text-[2.75rem]">
              Harder tests, on other machines
            </h2>
            <p className="text-vault-muted mt-4 max-w-xl text-lg text-pretty">
              Killing a database is not something to do to a server you are visiting. These were measured somewhere else, and each says where.
            </p>
            <Elsewhere />
          </section>
        </Engine>
      </main>
      <footer className="border-t border-white/12">
        <p className="text-vault-muted mx-auto max-w-7xl px-5 py-8 text-sm">Everyone here is invented and no real money moves. The payments, the database and the figures are real. jwallet is not connected to Stripe.</p>
      </footer>
    </div>
  );
}
