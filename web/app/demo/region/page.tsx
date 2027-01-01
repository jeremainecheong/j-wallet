import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Page } from "@/components/motion/Page";
import { Region } from "@/components/region/Region";
import { demoEnabled } from "@/lib/demo/config";
import type { Recording } from "@/lib/demo/region";
import recording from "@/lib/demo/regionRecording.json";

export const metadata: Metadata = {
  title: "Lose a whole region",
  description: "Pick one of three regions, and see what customers notice when it is gone.",
  robots: { index: false },
};

// The demo is one server and has no regions, so this plays back runs made elsewhere.
export default function RegionPage() {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="flex min-h-dvh flex-col overflow-x-clip">
        <DemoHeader wide="map" />
        <Region recording={recording as unknown as Recording} />
      </div>
    </Page>
  );
}
