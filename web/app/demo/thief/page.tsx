import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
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
    <div className="flex min-h-dvh flex-col overflow-x-clip bg-stage">
      <div>
        <DemoHeader />
      </div>
      <Thief recording={recording satisfies Chase} />
    </div>
  );
}
