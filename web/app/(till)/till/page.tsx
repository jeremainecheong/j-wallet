import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { WithTill } from "@/components/till/guard";
import { Register } from "@/components/till/Register";
import { Skeleton } from "@/components/ui/skeleton";
import { can } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import type { Till } from "@/lib/till/types";

export const metadata: Metadata = { title: "Sell" };

export default function SellPage() {
  return (
    <Suspense fallback={<RegisterSkeleton />}>
      <WithTill>
        {async (team) => {
          if (!can(team, "till.sell")) redirect("/till/sales");
          const till = await tillApi<Till>("", team.merchantId);
          return (
            <Register
              key={team.merchantId}
              shop={team.merchantId}
              name={till.merchant_name}
              currency={till.currency.toUpperCase()}
              items={till.items.filter((item) => !item.archived)}
              test={team.mode === "test"}
              mayEdit={can(team, "payments.manage")}
            />
          );
        }}
      </WithTill>
    </Suspense>
  );
}

function RegisterSkeleton() {
  return (
    <div className="grid flex-1 grid-cols-2 content-start gap-3 p-4 sm:grid-cols-3 md:p-6 lg:grid-cols-4" aria-busy="true" aria-label="Loading the till">
      {Array.from({ length: 8 }, (_, i) => (
        <Skeleton key={i} className="h-28 rounded-3xl" />
      ))}
    </div>
  );
}
