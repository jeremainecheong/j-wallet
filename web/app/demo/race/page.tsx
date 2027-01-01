import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Race } from "@/components/race/Race";
import { demoEnabled } from "@/lib/demo/config";
import recording from "@/lib/demo/raceRecording.json";

export const metadata: Metadata = {
  title: "Race two ledgers",
  description: "The database we use against a ledger we built ourselves, with as many payments to write down.",
  robots: { index: false },
};

// Neither ledger is on the demo server at this speed, so this plays back a run made elsewhere.
export default function RacePage() {
  if (!demoEnabled) notFound();
  return (
    <div className="text-vault-foreground flex min-h-dvh flex-col overflow-x-clip bg-[var(--vault)]" style={{ backgroundImage: "radial-gradient(50rem 40rem at 74% 24rem, oklch(1 0 0 / 0.07), transparent 70%)" }}>
      <div>
        <DemoHeader />
      </div>
      <Race recording={recording} />
    </div>
  );
}
