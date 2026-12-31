import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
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
    <div className="text-vault-foreground flex min-h-dvh flex-col overflow-x-clip bg-[var(--vault)]" style={{ backgroundImage: "radial-gradient(50rem 40rem at 74% 24rem, oklch(1 0 0 / 0.07), transparent 70%)" }}>
      <div>
        <DemoHeader />
      </div>
      <Region recording={recording as unknown as Recording} />
    </div>
  );
}
