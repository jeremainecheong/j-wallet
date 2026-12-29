import type { Metadata } from "next";
import { Suspense } from "react";
import { WithMerchant } from "@/components/merchant/guard";
import { RewardResults } from "@/components/rewards/RewardResults";
import { CurrentReward, SetUpReward } from "@/components/rewards/RewardSetup";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Skeleton } from "@/components/ui/skeleton";
import { usualSale, type RewardsReport } from "@/lib/merchant/rewards";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Rewards" };

export default function RewardsPage() {
  return (
    <>
      <PageHeader title="Rewards" description="Give regulars a reason to come back and to pay from their balance, which costs you less than a card." />
      <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Content() {
  const team = await currentTeam();
  const report = await teamApi<RewardsReport>(`/app/organisations/${team.organisation.id}/rewards?merchant_id=${team.merchantId}`);
  const shared = { shop: team.organisation.name, rates: report.rates, usual: usualSale(report), canManage: can(team, "account.manage") };
  const begun = report.program !== null || report.members > 0;
  return (
    <>
      {begun && <RewardResults report={report} />}
      {report.program ? (
        <CurrentReward key={report.program.id} program={report.program} {...shared} />
      ) : (
        <SetUpReward currency={report.outstanding.currency} again={begun} {...shared} />
      )}
    </>
  );
}
