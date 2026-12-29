import type { Metadata } from "next";
import { Suspense } from "react";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { FollowOrder } from "@/components/store/FollowOrder";
import { Skeleton } from "@/components/ui/skeleton";
import { storeOrder } from "@/lib/buyer/store";
import { StatusCard } from "../../checkout/[orderId]/parts";

export const metadata: Metadata = { title: "Your order", robots: { index: false } };

type Params = Promise<{ code: string }>;

// An order placed ahead: how far it is, where to pick it up, and its receipt afterwards.
export default function OrderPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className="mx-auto w-full max-w-md">
        <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
          <Order params={params} />
        </Suspense>
      </div>
    </BuyerShell>
  );
}

async function Order({ params }: { params: Params }) {
  const order = await storeOrder((await params).code);
  if (!order) {
    return (
      <StatusCard art="lost" title="No order here">
        Check the address in your email, or ask the shop.
      </StatusCard>
    );
  }
  return <FollowOrder initial={order} now={new Date().toISOString()} />;
}
