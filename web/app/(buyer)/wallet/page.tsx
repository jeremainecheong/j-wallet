import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { WalletHome } from "./WalletHome";

export const metadata: Metadata = { title: "Wallet" };

export default function WalletPage() {
  return (
    <BuyerShell>
      <WalletHome />
    </BuyerShell>
  );
}
