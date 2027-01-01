import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { Afresh } from "@/components/shell/Afresh";
import { Soon } from "@/components/shell/Soon";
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
    <Soon
      fallback={
        <TillPage title="Online orders" className="max-w-7xl">
          <Skeleton className="h-96 rounded-[1.75rem]" />
        </TillPage>
      }
    >
      <WithTill>{(team) => <Orders team={team} />}</WithTill>
    </Soon>
  );
}

async function Orders({ team }: { team: Team }) {
  const queue = await tillApi<Queue>("/orders", team.merchantId);
  if (!queue.store) return <NoStore mayOpen={can(team, "payments.manage")} />;
  return (
    <Afresh>
      <OrderQueue shop={team.merchantId} first={queue} maySell={can(team, "till.sell")} mayRefund={can(team, "payments.manage")} />
    </Afresh>
  );
}

function NoStore({ mayOpen }: { mayOpen: boolean }) {
  return (
    <TillPage title="Online orders">
      <div className="flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="bag" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[0.95]">Let customers order ahead</h2>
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
