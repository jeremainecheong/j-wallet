import { Suspense } from "react";
import { InstallCard } from "@/components/app/InstallCard";
import { AccountBanner } from "@/components/merchant/AccountBanner";
import { CollectedPanel } from "@/components/merchant/CollectedPanel";
import { NewOrderDialog } from "@/components/merchant/forms";
import { FirstSteps } from "@/components/merchant/FirstSteps";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { WithMerchant } from "@/components/merchant/guard";
import { Can } from "@/components/team/Can";
import { TeamPushCard } from "@/components/team/TeamPush";
import { OrderList } from "@/components/merchant/OrderList";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Skeleton } from "@/components/ui/skeleton";
import { merchantApi, type List, type Order } from "@/lib/merchant/api";
import { inTab } from "@/lib/merchant/orders";
import { soldByDay } from "@/lib/reports/api";
import { currentTeam } from "@/lib/team/api";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function OrdersPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <PageHeader title="Orders" description="Everything buyers owe you or have paid. Create an order to get a checkout link." actions={<Can permission="payments.manage"><NewOrderDialog /></Can>} />
      <Suspense fallback={null}>
        <AccountBanner />
      </Suspense>
      <Suspense fallback={<OrdersSkeleton />}>
        <WithMerchant>{() => Orders(searchParams)}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Orders(searchParams: SearchParams) {
  const [{ q }, page, team] = await Promise.all([searchParams, merchantApi<List<Order>>("/v1/orders?limit=100"), currentTeam()]);
  const search = typeof q === "string" ? q : "";
  // One clock for the server and the browser, so both write the same "3 h ago".
  const now = Math.floor(new Date().getTime() / 1000);
  if (page.data.length === 0) return <FirstSteps />;
  // One page of orders can be a day's worth. Then the chart comes from the report, which counts them all.
  const sold = page.has_more ? await soldByDay(page.data[0].currency) : null;
  return (
    <>
      {page.data.some((order) => inTab(order, "waiting")) && <KeepFresh />}
      {page.data.some((order) => inTab(order, "paid")) && (
        <div className="space-y-4 empty:hidden">
          <InstallCard title="Keep your shop on your phone">See each sale as it comes in, one tap from your home screen.</InstallCard>
          <TeamPushCard userId={team.user.id} />
        </div>
      )}
      <CollectedPanel orders={page.data} more={page.has_more} now={now} sold={sold} />
      <OrderList key={search} orders={page.data} more={page.has_more} now={now} initialSearch={search} />
    </>
  );
}

function OrdersSkeleton() {
  return (
    <div className="space-y-8" aria-busy="true" aria-label="Loading orders">
      <Skeleton className="h-[34rem] rounded-[2rem] sm:h-[29rem] md:h-[31rem]" />
      <Skeleton className="h-96 rounded-3xl" />
    </div>
  );
}
