import type { Metadata, Viewport } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { AlwaysBurgundy } from "@/components/shell/ThemeProvider";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { BANK_QUERY } from "@/graphql/bank";
import { SAVED_CARDS_QUERY } from "@/graphql/cards";
import { IDENTITY_QUERY } from "@/graphql/identity";
import { REWARDS_QUERY } from "@/graphql/rewards";
import { SAVINGS_QUERY } from "@/graphql/savings";
import { REQUESTS_QUERY } from "@/graphql/requests";
import { ACTIVITY_QUERY, WALLET_QUERY, historyVariables } from "@/graphql/wallet";
import { WalletHome } from "./WalletHome";

export const metadata: Metadata = { title: "Wallet" };
export const viewport: Viewport = { themeColor: "#2b0a16" };

export default function WalletPage() {
  return (
    <BuyerShell walletLink={false}>
      <AlwaysBurgundy />
      <div aria-hidden className="wallet-ground fixed inset-0 -z-10" />
      <EarlyFetch
        requests={[
          { query: WALLET_QUERY, variables: { currency: "USD" } },
          { query: SAVED_CARDS_QUERY },
          { query: ACTIVITY_QUERY, variables: historyVariables("USD") },
          { query: IDENTITY_QUERY },
          { query: REWARDS_QUERY },
          { query: BANK_QUERY, variables: { currency: "USD" } },
          { query: REQUESTS_QUERY },
          { query: SAVINGS_QUERY, variables: { currency: "USD" } },
        ]}
      />
      <WalletHome />
    </BuyerShell>
  );
}
