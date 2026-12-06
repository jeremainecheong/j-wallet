import { Suspense } from "react";
import { Placeholder } from "@/components/Placeholder";

async function OrderSummary({ params }: { params: Promise<{ orderId: string }> }) {
  const { orderId } = await params;
  return <p>Order {orderId}: funding options, approval and Stripe Elements card entry.</p>;
}

export default function CheckoutPage({ params }: { params: Promise<{ orderId: string }> }) {
  return (
    <Placeholder title="Checkout" phase="phase 2">
      <Suspense fallback={<p>Loading order…</p>}>
        <OrderSummary params={params} />
      </Suspense>
    </Placeholder>
  );
}
