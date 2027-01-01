import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Engine } from "@/components/engine/Engine";
import { demoEnabled } from "@/lib/demo/config";
import { Page } from "@/components/motion/Page";

export const metadata: Metadata = {
  title: "The engine",
  description: "Fire hundreds of payments at a real ledger, make things go wrong, and watch the total hold.",
  robots: { index: false },
};

// For people who build things: a ledger to push as hard as this server allows. What was measured elsewhere is on /engineering.
export default function EnginePage() {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="min-h-dvh overflow-x-clip">
        <DemoHeader wide="map" />
        <main>
          <Engine />
        </main>
        <footer className="border-t">
          <p className="text-muted-foreground mx-auto max-w-[84rem] px-5 py-8 text-sm">Everyone here is invented and no real money moves. The payments, the database and the figures are real. jwallet is not connected to Stripe.</p>
        </footer>
      </div>
    </Page>
  );
}
