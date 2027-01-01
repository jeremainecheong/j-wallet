import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { ArrowLeft } from "@/components/icons";
import { BackLink } from "@/components/shell/BackTo";
import { Soon } from "@/components/shell/Soon";
import { HoursPanel } from "@/components/staff/HoursPanel";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Skeleton } from "@/components/ui/skeleton";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Hours and tips" };

export default function TillHoursPage() {
  return (
    <TillPage
      title="Hours and tips"
      description="What each person worked, sold and gets in tips."
      action={
        <BackLink href="/till/staff" className="text-muted-foreground hover:text-foreground inline-flex items-center gap-2 text-sm">
          <ArrowLeft className="size-4" aria-hidden /> Staff
        </BackLink>
      }
    >
      <Soon fallback={<Skeleton className="h-[30rem] rounded-3xl" />}>
        <WithTill>
          {(team) => {
            if (!can(team, "location.run")) redirect("/dashboard/staff/hours");
            return HoursPanel();
          }}
        </WithTill>
      </Soon>
    </TillPage>
  );
}
