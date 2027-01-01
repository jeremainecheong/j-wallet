import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Soon } from "@/components/shell/Soon";
import { PlaceOrder } from "@/components/store/PlaceOrder";
import { Skeleton } from "@/components/ui/skeleton";
import { storeFront } from "@/lib/buyer/store";
import { CHECKOUT } from "../../../checkout/[orderId]/parts";

export const metadata: Metadata = { title: "Your order", robots: { index: false } };

type Params = Promise<{ slug: string }>;

// Between the basket and paying: when to pick it up, and a name to call.
export default function StoreCheckoutPage({ params }: { params: Params }) {
  return (
    <BuyerShell kept>
      <div className={CHECKOUT}>
        <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
          <Place params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function Place({ params }: { params: Params }) {
  const { slug } = await params;
  const store = await storeFront(slug);
  if (!store) redirect(`/s/${encodeURIComponent(slug)}`);
  return <PlaceOrder store={store} now={new Date().toISOString()} />;
}
