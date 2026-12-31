import { notFound } from "next/navigation";
import { Steps } from "@/components/start/Steps";
import { demoEnabled } from "@/lib/demo/config";

export default function StartLayout({ children }: { children: React.ReactNode }) {
  if (!demoEnabled) notFound();
  return (
    <div className="text-vault-foreground flex min-h-dvh flex-col overflow-x-clip bg-[var(--vault)]" style={{ backgroundImage: "radial-gradient(52rem 40rem at 68% 50%, oklch(1 0 0 / 0.07), transparent 70%)" }}>
      <Steps />
      {children}
    </div>
  );
}
