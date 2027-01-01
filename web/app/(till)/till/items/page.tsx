import type { Metadata } from "next";
import Link from "next/link";
import { ProductList } from "@/components/products/ProductList";
import { Soon } from "@/components/shell/Soon";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { TipsSwitch } from "@/components/till/TipsSwitch";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { NO_TAX, percent, rateFor, type TaxSettings } from "@/lib/tax";
import { can, type Team } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import type { Till } from "@/lib/till/types";

export const metadata: Metadata = { title: "Items" };

export default function ItemsPage() {
  return (
    <TillPage title="Items" description="What the till rings up with one tap, and how many are left.">
      <Soon fallback={<Skeleton className="h-[30rem] rounded-[1.75rem]" />}>
        <WithTill>{Items}</WithTill>
      </Soon>
    </TillPage>
  );
}

async function Items(team: Team) {
  const till = await tillApi<Till>("", team.merchantId);
  const mayEdit = can(team, "payments.manage");
  const tax = till.tax ?? NO_TAX;
  return (
    <div className="space-y-12">
      {mayEdit && (
      <div className="divide-y border-y">
      <section className="flex items-center justify-between gap-6 py-6">
        <div>
          <h2 id="tips-title" className="text-[1.15rem] font-semibold tracking-tight">
            Tips
          </h2>
          <p id="tips-text" className="text-muted-foreground mt-1 text-sm text-pretty">
            The customer can add one on their own phone before they pay. Nothing is chosen for them.
          </p>
        </div>
        <TipsSwitch on={till.tips} />
      </section>
      <section className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 py-6">
        <div>
          <h2 className="text-[1.15rem] font-semibold tracking-tight">Sales tax</h2>
          <p className="text-muted-foreground mt-1 text-sm text-pretty">{taxSummary(tax)}</p>
        </div>
        {can(team, "account.manage") && (
          <Button asChild variant="outline" size="sm">
            <Link href="/dashboard/settings#tax">{tax.rates.length ? "Change" : "Set up"}</Link>
          </Button>
        )}
      </section>
      </div>
      )}
      <ProductList products={till.items} currency={till.currency.toUpperCase()} tax={tax} mayEdit={mayEdit} mayCount={can(team, "till.sell")} />
    </div>
  );
}

function taxSummary(tax: TaxSettings): string {
  const usual = rateFor(tax, null);
  if (!usual) return tax.rates.length ? "Only on the items you chose a rate for." : "Not charged. Set a rate, and the till works it out on every sale.";
  return `${usual.name} at ${percent(usual.percent_ppm)}, ${tax.inclusive ? "already in your prices" : "added to your prices"}.`;
}
