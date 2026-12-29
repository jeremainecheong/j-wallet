import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { WithTill } from "@/components/till/guard";
import { ItemDialog, TipsSwitch } from "@/components/till/ItemForms";
import { TillPage } from "@/components/till/TillPage";
import { Skeleton } from "@/components/ui/skeleton";
import { restMoney } from "@/lib/merchant/format";
import { can, type Team } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import type { Till } from "@/lib/till/types";

export const metadata: Metadata = { title: "Items" };

export default function ItemsPage() {
  return (
    <TillPage title="Items" description="What the till can ring up with one tap.">
      <Suspense fallback={<Skeleton className="h-[30rem] rounded-3xl" />}>
        <WithTill>{Items}</WithTill>
      </Suspense>
    </TillPage>
  );
}

async function Items(team: Team) {
  if (!can(team, "payments.manage")) redirect("/till");
  const till = await tillApi<Till>("", team.merchantId);
  const items = till.items.filter((item) => !item.archived);
  return (
    <div className="space-y-6">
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
      <section className="surface overflow-hidden">
        <div className="flex items-center justify-between gap-4 p-6 pb-4">
          <h2 className="font-display text-xl">
            {items.length} {items.length === 1 ? "item" : "items"}
          </h2>
          <ItemDialog currency={till.currency} />
        </div>
        {items.length === 0 ? (
          <div className="flex flex-col items-center px-6 pt-4 pb-12 text-center">
            <ArtIcon name="coin" className="mb-4 size-28" />
            <p className="text-muted-foreground max-w-sm text-pretty">Start with the five things you sell most. Anything else can be typed as an amount.</p>
          </div>
        ) : (
          <ul className="divide-y border-t">
            {items.map((item) => (
              <li key={item.id} className="flex items-center gap-4 py-2.5 pr-3 pl-6">
                <span className="min-w-0 flex-1 font-medium break-words">{item.name}</span>
                <span className="tabular text-muted-foreground">{restMoney(item.price, till.currency)}</span>
                <ItemDialog currency={till.currency} item={item} />
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
