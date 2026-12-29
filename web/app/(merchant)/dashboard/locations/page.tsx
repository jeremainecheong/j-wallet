import type { Metadata } from "next";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { MapPin } from "@/components/icons";
import { LocationDialog } from "@/components/locations/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Can } from "@/components/team/Can";
import { Skeleton } from "@/components/ui/skeleton";
import type { Location } from "@/lib/merchant/locations";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Locations" };

export default function LocationsPage() {
  return (
    <>
      <PageHeader
        title="Locations"
        description="The places you sell from. Add one for each shop, stall or van."
        actions={
          <Can permission="account.manage">
            <LocationDialog />
          </Can>
        }
      />
      <Suspense fallback={<Skeleton className="h-72 rounded-3xl" />}>
        <WithMerchant>{() => Locations()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Locations() {
  const team = await currentTeam();
  const { data } = await teamApi<{ data: Location[] }>(`/app/organisations/${team.organisation.id}/locations?merchant_id=${team.merchantId}`);
  if (data.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="receipt" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Selling from one place?</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Then there is nothing to set up here. Once you open a second one, add them both to keep their sales apart.
        </p>
      </div>
    );
  }
  const manage = can(team, "account.manage");
  return (
    <ul className="surface rise-in divide-y overflow-hidden">
      {data.map((location) => (
        <li key={location.id} className="flex items-center gap-4 px-5 py-4 md:px-6 big-text:flex-wrap">
          <MapPin className="text-muted-foreground size-5 shrink-0" aria-hidden />
          <div className="min-w-0 flex-1 big-text:basis-3/5">
            <p className="font-medium break-words">{location.name}</p>
            {location.address && <p className="text-muted-foreground text-sm break-words">{location.address}</p>}
          </div>
          {manage && <LocationDialog location={location} />}
        </li>
      ))}
    </ul>
  );
}
