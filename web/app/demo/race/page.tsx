import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Page } from "@/components/motion/Page";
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
    <Page>
      <div className="flex min-h-dvh flex-col overflow-x-clip">
        <DemoHeader wide="map" />
        <Race recording={recording} />
      </div>
    </Page>
  );
}
