import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { OrderQueue } from "@/components/store/OrderQueue";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { Queue } from "@/lib/store/types";
import { can, type Team } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";

export const metadata: Metadata = { title: "Online orders" };

export default function OrdersPage() {
  return (
    <Suspense
      fallback={
        <TillPage title="Online orders" className="max-w-7xl">
          <Skeleton className="h-96 rounded-[2rem]" />
        </TillPage>
      }
    >
      <WithTill>{(team) => <Orders team={team} />}</WithTill>
    </Suspense>
  );
}

async function Orders({ team }: { team: Team }) {
  const queue = await tillApi<Queue>("/orders", team.merchantId);
  if (!queue.store) return <NoStore mayOpen={can(team, "payments.manage")} />;
  return <OrderQueue shop={team.merchantId} first={queue} maySell={can(team, "till.sell")} mayRefund={can(team, "payments.manage")} />;
}

function NoStore({ mayOpen }: { mayOpen: boolean }) {
  return (
    <TillPage title="Online orders">
      <div className="surface flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="pocket" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Let customers order ahead</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          {mayOpen
            ? "Your items are already here. Say when you are open, share the address, and paid orders land on this screen."
            : "Once your manager opens the online store, paid orders land on this screen."}
        </p>
        {mayOpen && (
          <Button asChild size="lg" className="mt-6">
            <Link href="/dashboard/store">Open your store</Link>
          </Button>
        )}
      </div>
    </TillPage>
  );
}
