import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Soon } from "@/components/shell/Soon";
import { StoreFrontView } from "@/components/store/StoreFront";
import { Skeleton } from "@/components/ui/skeleton";
import { storeFront } from "@/lib/buyer/store";
import { StatusCard } from "../../checkout/[orderId]/parts";

type Params = Promise<{ slug: string }>;

export async function generateMetadata({ params }: { params: Params }): Promise<Metadata> {
  const store = await storeFront((await params).slug).catch(() => null);
  if (!store) return { title: "Store", robots: { index: false } };
  const title = `Order from ${store.merchantName}`;
  const description = store.about.split("\n")[0] || `Order ahead and pick up at ${store.address}.`;
  return { title, description, openGraph: { title, description, ...(store.photoId ? { images: [`/photos/${store.photoId}`] } : {}) } };
}

// A shop's own store: anyone with the address can order ahead and pick up.
export default function StorePage({ params }: { params: Params }) {
  return (
    <BuyerShell wide>
      <Soon fallback={<StoreSkeleton />}>
        <Store params={params} />
      </Soon>
    </BuyerShell>
  );
}

async function Store({ params }: { params: Params }) {
  const store = await storeFront((await params).slug);
  if (!store) {
    return (
      <div className="mx-auto max-w-md">
        <StatusCard art="bag" title="No store here">
          Check the address, or ask the shop for its link.
        </StatusCard>
      </div>
    );
  }
  return <StoreFrontView store={store} now={new Date().toISOString()} />;
}

function StoreSkeleton() {
  return (
    <div aria-busy="true" aria-label="Loading the store" className="space-y-6">
      <Skeleton className="h-95 rounded-[1.75rem]" />
      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 md:gap-5 lg:grid-cols-4">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton key={i} className="aspect-square rounded-[1.25rem]" />
        ))}
      </div>
    </div>
  );
}
