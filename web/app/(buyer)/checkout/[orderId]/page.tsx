import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Soon } from "@/components/shell/Soon";
import { CHECKOUT_QUERY } from "@/graphql/checkout";
import { ORDER_ID } from "@/lib/earlyFetch";
import { Checkout } from "./Checkout";
import { CHECKOUT } from "./parts";

export const metadata: Metadata = { title: "Checkout" };

async function CheckoutForOrder({ params }: { params: Promise<{ orderId: string }> }) {
  const { orderId } = await params;
  return <Checkout orderId={orderId} />;
}

export default function CheckoutPage({ params }: { params: Promise<{ orderId: string }> }) {
  return (
    <BuyerShell>
      <EarlyFetch requests={[{ query: CHECKOUT_QUERY, variables: { orderId: ORDER_ID } }]} />
      <div className={CHECKOUT}>
        <Soon fallback={null}>
          <CheckoutForOrder params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}
