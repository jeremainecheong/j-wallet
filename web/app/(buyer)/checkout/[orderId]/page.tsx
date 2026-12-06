import { Suspense } from "react";
import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Checkout } from "./Checkout";

export const metadata: Metadata = { title: "Checkout" };

async function CheckoutForOrder({ params }: { params: Promise<{ orderId: string }> }) {
  const { orderId } = await params;
  return <Checkout orderId={orderId} />;
}

export default function CheckoutPage({ params }: { params: Promise<{ orderId: string }> }) {
  return (
    <BuyerShell>
      <div className="mx-auto w-full max-w-md">
        <Suspense fallback={null}>
          <CheckoutForOrder params={params} />
        </Suspense>
      </div>
    </BuyerShell>
  );
}
