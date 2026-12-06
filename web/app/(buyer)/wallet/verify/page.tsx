import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { VerifyIdentity } from "./VerifyIdentity";

export const metadata: Metadata = { title: "Verify your identity" };

export default function VerifyPage() {
  return (
    <BuyerShell>
      <VerifyIdentity />
    </BuyerShell>
  );
}
