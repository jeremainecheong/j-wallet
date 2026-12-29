import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { DayView } from "@/components/till/DayView";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Skeleton } from "@/components/ui/skeleton";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Today" };

export default function DayPage() {
  return (
    <TillPage title="Day summary" description="What the till took, and who took it.">
      <Suspense fallback={<Skeleton className="h-[34rem] rounded-[2rem]" />}>
        <WithTill>
          {(team) => {
            if (!can(team, "business.view")) redirect("/till");
            return <DayView key={team.merchantId} shop={team.merchantId} />;
          }}
        </WithTill>
      </Suspense>
    </TillPage>
  );
}
