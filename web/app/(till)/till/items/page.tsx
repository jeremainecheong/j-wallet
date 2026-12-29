import type { Metadata } from "next";
import { Suspense } from "react";
import { ProductList } from "@/components/products/ProductList";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { TipsSwitch } from "@/components/till/TipsSwitch";
import { Skeleton } from "@/components/ui/skeleton";
import { can, type Team } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import type { Till } from "@/lib/till/types";

export const metadata: Metadata = { title: "Items" };

export default function ItemsPage() {
  return (
    <TillPage title="Items" description="What the till rings up with one tap, and how many are left.">
      <Suspense fallback={<Skeleton className="h-[30rem] rounded-3xl" />}>
        <WithTill>{Items}</WithTill>
      </Suspense>
    </TillPage>
  );
}

async function Items(team: Team) {
  const till = await tillApi<Till>("", team.merchantId);
  const mayEdit = can(team, "payments.manage");
  return (
    <div className="space-y-6">
      {mayEdit && (
      <section className="surface flex items-center justify-between gap-6 p-6">
        <div>
          <h2 id="tips-title" className="font-medium">
            Tips
          </h2>
          <p id="tips-text" className="text-muted-foreground mt-1 text-sm text-pretty">
            The customer can add one on their own phone before they pay. Nothing is chosen for them.
          </p>
        </div>
        <TipsSwitch on={till.tips} />
      </section>
      )}
      <ProductList products={till.items} currency={till.currency.toUpperCase()} mayEdit={mayEdit} mayCount={can(team, "till.sell")} />
    </div>
  );
}
