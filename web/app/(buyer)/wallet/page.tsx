import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { SAVED_CARDS_QUERY } from "@/graphql/cards";
import { IDENTITY_QUERY } from "@/graphql/identity";
import { WALLET_QUERY } from "@/graphql/wallet";
import { WalletHome } from "./WalletHome";

export const metadata: Metadata = { title: "Wallet" };

export default function WalletPage() {
  return (
    <BuyerShell walletLink={false}>
      <EarlyFetch
        requests={[{ query: WALLET_QUERY, variables: { currency: "USD" } }, { query: SAVED_CARDS_QUERY }, { query: IDENTITY_QUERY }]}
      />
      <WalletHome />
    </BuyerShell>
  );
}
