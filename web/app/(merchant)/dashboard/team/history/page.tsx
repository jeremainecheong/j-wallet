import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Coin } from "@/components/brand/Coin";
import { ChevronLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { RoleNotice } from "@/components/team/RoleNotice";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import type { List } from "@/lib/merchant/api";
import { unixTime } from "@/lib/merchant/format";
import { currentTeam, teamApi } from "@/lib/team/api";
import { describeEvent } from "@/lib/team/format";
import { can } from "@/lib/team/team";
import type { HistoryEvent } from "@/lib/team/types";

export const metadata: Metadata = { title: "History" };

type SearchParams = Promise<{ before?: string | string[] }>;

export default function HistoryPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/team">
          <ChevronLeft /> Team
        </Link>
      </Button>
      <PageHeader title="History" description="What everyone on the team did, newest first. Nobody can edit or delete it." />
      <Suspense fallback={<Skeleton className="h-96 rounded-2xl" />}>
        <WithMerchant>{() => Events({ searchParams })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Events({ searchParams }: { searchParams: SearchParams }) {
  const team = await currentTeam();
  if (!can(team, "team.manage")) return <RoleNotice>Only owners and admins can see the team&apos;s history.</RoleNotice>;

  const { before } = await searchParams;
  const query = new URLSearchParams({ limit: "50", ...(typeof before === "string" ? { before } : {}) });
  const page = await teamApi<List<HistoryEvent>>(`/app/organisations/${team.organisation.id}/audit_events?${query}`);
  if (page.data.length === 0) {
    return (
      <Card>
        <CardContent className="text-muted-foreground py-16 text-center text-sm">Nothing here yet.</CardContent>
      </Card>
    );
  }
  return (
    <>
      <Card className="py-2">
        <ul className="divide-y">
          {page.data.map((event) => (
            <li key={event.id} className="flex items-start gap-4 px-6 py-4">
              <Coin name={event.actor} className="size-8 text-sm" />
              <div className="min-w-0 flex-1 sm:flex sm:items-baseline sm:gap-6">
                <p className="min-w-0 flex-1 text-sm break-words">
                  <span className="font-medium">{event.actor}</span> {describeEvent(event)}
                </p>
                <p className="text-muted-foreground shrink-0 text-xs">{unixTime(event.created)}</p>
              </div>
            </li>
          ))}
        </ul>
      </Card>
      <div className="flex justify-between">
        {before ? (
          <Button asChild variant="outline" size="sm">
            <Link href="/dashboard/team/history">Back to newest</Link>
          </Button>
        ) : (
          <span />
        )}
        {page.has_more && (
          <Button asChild variant="outline" size="sm">
            <Link href={`/dashboard/team/history?before=${page.data[page.data.length - 1].id}`}>Older</Link>
          </Button>
        )}
      </div>
    </>
  );
}
