import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Soon } from "@/components/shell/Soon";
import { SUBSCRIPTION_QUERY } from "@/graphql/subscriptions";
import { ORDER_ID } from "@/lib/earlyFetch";
import { CHECKOUT } from "../../checkout/[orderId]/parts";
import { SubscriptionPage } from "./SubscriptionPage";

export const metadata: Metadata = { title: "Subscription", robots: { index: false } };

async function One({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  return <SubscriptionPage id={id} />;
}

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return (
    <BuyerShell>
      <EarlyFetch requests={[{ query: SUBSCRIPTION_QUERY, variables: { id: ORDER_ID, currency: "USD" } }]} />
      <div className={CHECKOUT}>
        <Soon fallback={null}>
          <One params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}
