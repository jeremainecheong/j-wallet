import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Soon } from "@/components/shell/Soon";
import { DayView } from "@/components/till/DayView";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { seesTakings } from "@/lib/team/team";
import { openTill } from "@/lib/till/api";

export const metadata: Metadata = { title: "Today" };

export default function DayPage() {
  return (
    <TillPage
      title="Day summary"
      description="What the shop took, and who took it."
      action={
        <Button asChild variant="outline">
          <Link href="/till/day/closings">Closed days</Link>
        </Button>
      }
    >
      <Soon fallback={<Skeleton className="h-[34rem] rounded-[2rem]" />}>
        <WithTill>
          {async (team) => {
            if (!seesTakings(team)) redirect("/till");
            const { registers } = await openTill(team.merchantId);
            return <DayView key={team.merchantId} shop={team.merchantId} registers={registers} all={team.organisation.locations ? "All your tills" : "The whole shop"} />;
          }}
        </WithTill>
      </Soon>
    </TillPage>
  );
}
