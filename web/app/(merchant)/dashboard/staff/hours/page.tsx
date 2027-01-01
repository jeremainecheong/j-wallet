import type { Metadata } from "next";
import { Suspense } from "react";
import { ArrowLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { BackLink } from "@/components/shell/BackTo";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { HoursPanel } from "@/components/staff/HoursPanel";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";

export const metadata: Metadata = { title: "Hours and tips" };

export default function HoursPage() {
  return (
    <>
      <PageHeader
        title="Hours and tips"
        description="What each person worked, sold and gets in tips."
        actions={
          <Button asChild variant="outline">
            <BackLink href="/dashboard/staff">
              <ArrowLeft /> Till staff
            </BackLink>
          </Button>
        }
      />
      <Suspense fallback={<Skeleton className="h-[30rem] rounded-3xl" />}>
        <WithMerchant>{() => HoursPanel()}</WithMerchant>
      </Suspense>
    </>
  );
}
