import type { Metadata } from "next";
import { BankStep } from "@/components/buyer/BankStep";
import { EmbedFrame } from "@/components/embed/EmbeddedCheckout";

export const metadata: Metadata = { title: "Checkout", robots: { index: false } };

// The checkout as other websites show it, in the window public/embed/v1.js opens. No header, no menu, no session.
export default function EmbedLayout({ children }: { children: React.ReactNode }) {
  return (
    <main aria-label="Checkout" className="bg-card min-h-dvh">
      <EmbedFrame>{children}</EmbedFrame>
      <BankStep />
    </main>
  );
}
