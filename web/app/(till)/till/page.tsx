import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { WithTill } from "@/components/till/guard";
import { AwayLock } from "@/components/till/AwayLock";
import { ChooseTill } from "@/components/till/ChooseTill";
import { Register } from "@/components/till/Register";
import { StartWork } from "@/components/till/StartWork";
import { WhoIsIt } from "@/components/till/WhoIsIt";
import { Skeleton } from "@/components/ui/skeleton";
import { NO_TAX } from "@/lib/tax";
import { can } from "@/lib/team/team";
import { openTill } from "@/lib/till/api";

export const metadata: Metadata = { title: "Sell" };

export default function SellPage() {
  return (
    <Suspense fallback={<RegisterSkeleton />}>
      <WithTill>
        {async (team) => {
          if (!can(team, "till.sell")) redirect("/till/sales");
          const till = await openTill(team.merchantId);
          if (till.registers.length > 0 && !till.register) return <ChooseTill shop={team.merchantId} registers={till.registers} />;
          if (till.staff.length > 0 && !till.person) return <WhoIsIt shop={team.merchantId} staff={till.staff} />;
          return (
            <>
              <AwayLock shop={team.merchantId} locks={till.staff.length > 0} />
              <StartWork key={`${team.merchantId} ${till.person?.id}`} shop={team.merchantId} person={till.clock ? till.person : null}>
                <Register
                  key={team.merchantId}
                  shop={team.merchantId}
                  name={till.merchant_name}
                  currency={till.currency.toUpperCase()}
                  items={till.items.filter((item) => !item.archived)}
                  tax={till.tax ?? NO_TAX}
                  test={team.mode === "test"}
                  mayEdit={can(team, "payments.manage")}
                />
              </StartWork>
            </>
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
