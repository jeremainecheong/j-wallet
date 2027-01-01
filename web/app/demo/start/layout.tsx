import { notFound } from "next/navigation";
import { Steps } from "@/components/start/Steps";
import { demoEnabled } from "@/lib/demo/config";

export default function StartLayout({ children }: { children: React.ReactNode }) {
  if (!demoEnabled) notFound();
  return (
    <div className="flex min-h-dvh flex-col overflow-x-clip bg-stage">
      <Steps />
      {children}
    </div>
  );
}
