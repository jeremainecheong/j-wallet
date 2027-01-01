import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Soon } from "@/components/shell/Soon";
import { FollowOrder } from "@/components/store/FollowOrder";
import { Skeleton } from "@/components/ui/skeleton";
import { storeOrder } from "@/lib/buyer/store";
import { CHECKOUT, StatusCard } from "../../checkout/[orderId]/parts";

export const metadata: Metadata = { title: "Your order", robots: { index: false } };

type Params = Promise<{ code: string }>;

// An order placed ahead: how far it is, where to pick it up, and its receipt afterwards.
export default function OrderPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className={CHECKOUT}>
        <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
          <Order params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function Order({ params }: { params: Params }) {
  const order = await storeOrder((await params).code);
  if (!order) {
    return (
      <StatusCard art="bag" title="No order here">
        Check the address in your email, or ask the shop.
      </StatusCard>
    );
  }
  return <FollowOrder initial={order} now={new Date().toISOString()} />;
}
