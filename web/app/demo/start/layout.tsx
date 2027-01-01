import { notFound } from "next/navigation";
import { Page } from "@/components/motion/Page";
import { Steps } from "@/components/start/Steps";
import { demoEnabled } from "@/lib/demo/config";

export default function StartLayout({ children }: { children: React.ReactNode }) {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="flex min-h-dvh flex-col overflow-x-clip">
        <Steps />
        {children}
      </div>
    </Page>
  );
}
