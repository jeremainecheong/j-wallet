import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { CloseTill } from "@/components/till/CloseTill";
import { closingPlace } from "@/components/till/ClosingFigures";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { whoAndWhere } from "@/components/till/whoAndWhere";
import { Skeleton } from "@/components/ui/skeleton";
import { can, type Team } from "@/lib/team/team";
import { openTill, tillApi } from "@/lib/till/api";
import type { Closing } from "@/lib/till/types";

export const metadata: Metadata = { title: "End the day" };

export default function ClosePage() {
  return (
    <Suspense fallback={<Skeleton className="mx-auto mt-10 h-[30rem] w-full max-w-md rounded-3xl" />}>
      <WithTill>{Close}</WithTill>
    </Suspense>
  );
}

async function Close(team: Team) {
  if (!can(team, "till.sell")) redirect("/till/day/closings");
  const till = await openTill(team.merchantId);
  const question = whoAndWhere(till, team.merchantId);
  if (question) return question;
  const now = await tillApi<Closing>("/closings/now", team.merchantId);
  return (
    <TillPage title="End the day" description="Counts everything this till sold since the last time you closed it.">
      <CloseTill
        key={now.opened}
        shop={team.merchantId}
        place={closingPlace(now, team.organisation.name)}
        now={now}
        working={till.staff.filter((person) => person.working_since).map(({ name }) => name)}
      />
    </TillPage>
  );
}
