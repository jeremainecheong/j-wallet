import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { DemoInbox } from "./DemoInbox";

export const metadata: Metadata = { title: "Inbox", robots: { index: false } };

export default function InboxPage() {
  return (
    <BuyerShell inboxLink={false} wide>
      <DemoInbox />
    </BuyerShell>
  );
}
