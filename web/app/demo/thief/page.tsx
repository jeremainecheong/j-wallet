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
    <div className="text-vault-foreground flex min-h-dvh flex-col overflow-x-clip bg-[var(--vault)]" style={{ backgroundImage: "radial-gradient(50rem 40rem at 74% 24rem, oklch(1 0 0 / 0.07), transparent 70%)" }}>
      <div>
        <DemoHeader />
      </div>
      <Thief recording={recording satisfies Chase} />
    </div>
  );
}
