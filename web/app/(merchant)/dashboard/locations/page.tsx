import type { Metadata } from "next";
import { ArtIcon } from "@/components/art-icons";
import { MapPin } from "@/components/icons";
import { LocationDialog } from "@/components/locations/forms";
import { TillDialog } from "@/components/locations/tills";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { Can } from "@/components/team/Can";
import { Skeleton } from "@/components/ui/skeleton";
import type { Location } from "@/lib/merchant/locations";
import type { Register } from "@/lib/till/types";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Locations" };

export default function LocationsPage() {
  return (
    <>
      <PageHeader
        title="Locations"
        description="The places you sell from, and the tills in each. Add one for each shop, stall or van."
        actions={
          <Can permission="account.manage">
            <LocationDialog />
          </Can>
        }
      />
      <Soon fallback={<Skeleton className="h-72 rounded-[1.75rem]" />}>
        <WithMerchant>{() => Locations()}</WithMerchant>
      </Soon>
    </>
  );
}

async function Locations() {
  const team = await currentTeam();
  const read = <T,>(what: string) => teamApi<{ data: T[] }>(`/app/organisations/${team.organisation.id}/${what}?merchant_id=${team.merchantId}`);
  const [{ data }, { data: tills }] = await Promise.all([read<Location>("locations"), read<Register>("tills")]);
  if (data.length === 0) {
    return (
      <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="key" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[0.95]">Selling from one place?</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Then there is nothing to set up here. Once you open a second one, add them both to keep their sales apart.
        </p>
      </div>
    );
  }
  const manage = can(team, "account.manage");
  return (
    <ul className="rise-in divide-y border-y">
      {data.map((location) => (
        <li key={location.id} className="space-y-4 py-6">
          <div className="flex items-center gap-4 big-text:flex-wrap">
            <span className="bg-accent grid size-11 shrink-0 place-items-center rounded-full">
              <MapPin className="size-5" aria-hidden />
            </span>
            <div className="min-w-0 flex-1 big-text:basis-3/5">
              <p className="text-[1.15rem] font-semibold tracking-tight break-words">{location.name}</p>
              {location.address && <p className="text-muted-foreground break-words">{location.address}</p>}
            </div>
            {manage && <LocationDialog location={location} />}
          </div>
          <Tills location={location.id} tills={tills.filter((till) => till.location === location.id)} manage={manage} />
        </li>
      ))}
    </ul>
  );
}

function Tills({ location, tills, manage }: { location: string; tills: Register[]; manage: boolean }) {
  if (!manage && tills.length === 0) return null;
  return (
    <ul className="flex flex-wrap items-center gap-2 md:pl-15" aria-label="Tills">
      {tills.map((till) => (
        <li key={till.id}>{manage ? <TillDialog location={location} till={till} /> : <span className="bg-muted block rounded-full px-3 py-1.5 text-sm">{till.name}</span>}</li>
      ))}
      {manage && (
        <li>
          <TillDialog location={location} next={`Till ${tills.length + 1}`} />
        </li>
      )}
    </ul>
  );
}
