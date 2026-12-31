import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Engine } from "@/components/engine/Engine";
import { demoEnabled } from "@/lib/demo/config";

export const metadata: Metadata = {
  title: "The engine",
  description: "Fire hundreds of payments at a real ledger, make things go wrong, and watch the total hold.",
  robots: { index: false },
};

// For people who build things: a ledger to push as hard as this server allows. What was measured elsewhere is on /engineering.
export default function EnginePage() {
  if (!demoEnabled) notFound();
  return (
    <div
      className="text-vault-foreground min-h-dvh overflow-x-clip bg-[var(--vault)]"
      // One light, behind the ring. The engraving here is what the payments draw.
      style={{ backgroundImage: "radial-gradient(46rem 40rem at 68% 28rem, oklch(1 0 0 / 0.09), transparent 70%)" }}
    >
      <DemoHeader wide />
      <main>
        <Engine />
      </main>
      <footer className="border-t border-white/12">
        <p className="text-vault-muted mx-auto max-w-7xl px-5 py-8 text-sm">Everyone here is invented and no real money moves. The payments, the database and the figures are real. jwallet is not connected to Stripe.</p>
      </footer>
    </div>
  );
}
