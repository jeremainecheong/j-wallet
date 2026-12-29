import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { Clock } from "@/components/icons";
import { AddStaff, StaffList } from "@/components/staff/StaffList";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Staff" };

// For a manager, who has the till and no dashboard. Everyone else finds the same people there.
export default function TillStaffPage() {
  return (
    <TillPage
      title="Staff"
      description="Who sells at your tills. They tap their name and type a PIN."
      action={
        <div className="flex flex-wrap gap-3">
          <Button asChild variant="outline">
            <Link href="/till/staff/hours">
              <Clock /> Hours and tips
            </Link>
          </Button>
          <Suspense fallback={null}>
            <AddStaff />
          </Suspense>
        </div>
      }
    >
      <Suspense fallback={<Skeleton className="h-72 rounded-3xl" />}>
        <WithTill>
          {(team) => {
            if (!can(team, "location.run")) redirect("/dashboard/staff");
            return StaffList();
          }}
        </WithTill>
      </Suspense>
    </TillPage>
  );
}
