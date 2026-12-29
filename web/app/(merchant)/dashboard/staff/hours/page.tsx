import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArrowLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { HoursView } from "@/components/staff/HoursView";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { Location } from "@/lib/merchant/locations";
import type { StaffMember, StaffRules } from "@/lib/merchant/staff";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Hours and tips" };

export default function HoursPage() {
  return (
    <>
      <PageHeader
        title="Hours and tips"
        description="What each person worked, sold and gets in tips."
        actions={
          <Button asChild variant="outline">
            <Link href="/dashboard/staff">
              <ArrowLeft /> Till staff
            </Link>
          </Button>
        }
      />
      <Suspense fallback={<Skeleton className="h-[30rem] rounded-3xl" />}>
        <WithMerchant>{() => View()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function View() {
  const team = await currentTeam();
  const read = <T,>(what: string) => teamApi<T>(`/app/organisations/${team.organisation.id}/${what}?merchant_id=${team.merchantId}`);
  const [staff, locations, rules] = await Promise.all([read<{ data: StaffMember[] }>("staff"), read<{ data: Location[] }>("locations"), read<StaffRules>("staff_settings")]);
  return <HoursView key={team.merchantId} staff={staff.data} locations={locations.data} rules={rules} manage={can(team, "team.manage")} />;
}
