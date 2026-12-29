import { Suspense } from "react";
import { CheckoutSkeleton } from "@/app/(buyer)/checkout/[orderId]/parts";
import { EmbeddedCheckout } from "@/components/embed/EmbeddedCheckout";

type Params = Promise<{ orderId: string }>;

export default function EmbeddedOrderPage({ params }: { params: Params }) {
  return (
    <Suspense fallback={<CheckoutSkeleton />}>
      <PayOrder params={params} />
    </Suspense>
  );
}

const PayOrder = async ({ params }: { params: Params }) => <EmbeddedCheckout orderId={(await params).orderId} />;
