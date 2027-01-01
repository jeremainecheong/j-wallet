import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Page } from "@/components/motion/Page";
import { Thief } from "@/components/thief/Thief";
import type { Chase } from "@/lib/demo/chase";
import recording from "@/lib/demo/chaseRecording.json";
import { demoEnabled } from "@/lib/demo/config";

export const metadata: Metadata = {
  title: "Follow the stolen money",
  description: "Steal $240 and pass it on. Every transfer looks fine by itself, and the thief is caught all the same.",
  robots: { index: false },
};

export default function ThiefPage() {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="flex min-h-dvh flex-col overflow-x-clip">
        <DemoHeader wide="map" />
        <Thief recording={recording satisfies Chase} />
      </div>
    </Page>
  );
}
