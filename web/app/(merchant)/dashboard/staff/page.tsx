import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Clock } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { AddStaff, StaffList } from "@/components/staff/StaffList";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";

export const metadata: Metadata = { title: "Till staff" };

export default function StaffPage() {
  return (
    <>
      <PageHeader
        title="Till staff"
        description="Everyone who sells at your tills. They tap their name and type a PIN, so each sale has a name on it."
        actions={
          <>
            <Button asChild variant="outline">
              <Link href="/dashboard/staff/hours">
                <Clock /> Hours and tips
              </Link>
            </Button>
            <Suspense fallback={null}>
              <AddStaff />
            </Suspense>
          </>
        }
      />
      <Suspense fallback={<Skeleton className="h-72 rounded-3xl" />}>
        <WithMerchant>{() => StaffList()}</WithMerchant>
      </Suspense>
    </>
  );
}
