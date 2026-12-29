import type { Metadata } from "next";
import { Suspense } from "react";
import { BuyerShell } from "@/components/shell/BuyerShell";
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
    <BuyerShell>
      <Suspense fallback={<StoreSkeleton />}>
        <Store params={params} />
      </Suspense>
    </BuyerShell>
  );
}

async function Store({ params }: { params: Params }) {
  const store = await storeFront((await params).slug);
  if (!store) {
    return (
      <div className="mx-auto max-w-md">
        <StatusCard art="lost" title="No store here">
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
      <Skeleton className="h-64 rounded-[2rem]" />
      <div className="grid gap-3 sm:grid-cols-2">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton key={i} className="h-32 rounded-3xl" />
        ))}
      </div>
    </div>
  );
}
