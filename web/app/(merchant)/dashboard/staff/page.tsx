import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Coin } from "@/components/brand/Coin";
import { Clock } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StaffDialog } from "@/components/staff/forms";
import { Rules } from "@/components/staff/Rules";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { Location } from "@/lib/merchant/locations";
import { worksAt, type StaffMember, type StaffRules } from "@/lib/merchant/staff";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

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
              <Add />
            </Suspense>
          </>
        }
      />
      <Suspense fallback={<Skeleton className="h-72 rounded-3xl" />}>
        <WithMerchant>{() => Staff()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function ask<T>(what: "staff" | "locations" | "staff_settings"): Promise<T> {
  const team = await currentTeam();
  return teamApi<T>(`/app/organisations/${team.organisation.id}/${what}?merchant_id=${team.merchantId}`);
}
const read = async <T,>(what: "staff" | "locations") => (await ask<{ data: T[] }>(what)).data;

// Without its locations the button would offer the wrong choices, so it stays away when they cannot be read.
async function Add() {
  if (!can(await currentTeam(), "team.manage")) return null;
  const locations = await read<Location>("locations").catch(() => null);
  return locations && <StaffDialog locations={locations} />;
}

async function Staff() {
  const [staff, locations, rules, team] = await Promise.all([read<StaffMember>("staff"), read<Location>("locations"), ask<StaffRules>("staff_settings"), currentTeam()]);
  if (staff.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="receipt" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">More than one person at the till?</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Add them here and the till asks who is selling. They need no email address, only a name and a PIN.
        </p>
      </div>
    );
  }
  const manage = can(team, "team.manage");
  return (
    <div className="space-y-6">
    <ul className="surface rise-in divide-y overflow-hidden">
      {staff.map((person) => (
        <li key={person.id} className="big-text:flex-wrap flex items-center gap-4 px-5 py-4 md:px-6">
          <Coin name={person.name} />
          <div className="big-text:basis-3/5 min-w-0 flex-1">
            <p className="flex flex-wrap items-center gap-2 font-medium break-words">
              {person.name}
              {person.locked && <Badge variant="outline">Needs a new PIN</Badge>}
            </p>
            {locations.length > 0 && <p className="text-muted-foreground text-sm break-words">{worksAt(person, locations)}</p>}
          </div>
          {manage && <StaffDialog person={person} locations={locations} />}
        </li>
      ))}
    </ul>
    <Rules rules={rules} manage={manage} />
    </div>
  );
}
