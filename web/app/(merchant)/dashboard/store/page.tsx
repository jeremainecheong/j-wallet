import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { Check, CircleDashed, ExternalLink } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { DoorSign } from "@/components/store/DoorSign";
import { PublishButton } from "@/components/store/PublishButton";
import { ShareStore } from "@/components/store/ShareStore";
import { StoreForm } from "@/components/store/StoreForm";
import { StorePreview } from "@/components/store/StorePreview";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { Location } from "@/lib/merchant/locations";
import type { Product } from "@/lib/products/types";
import type { StoreSettings } from "@/lib/store/types";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { openTill, tillApi } from "@/lib/till/api";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Online store" };

export default function StorePage() {
  return (
    <>
      <PageHeader title="Online store" description="Customers order ahead and pick up. It sells the same items as your till, from the same stock." />
      <SwitchedOff feature="online_store" />
      <Soon fallback={<Skeleton className="h-[40rem] rounded-[1.75rem]" />}>
        <WithMerchant>{() => Store()}</WithMerchant>
      </Soon>
    </>
  );
}

async function Store() {
  const team = await currentTeam();
  const [{ store }, till, { data: locations }] = await Promise.all([
    tillApi<{ store: StoreSettings | null }>("/store", team.merchantId),
    openTill(team.merchantId),
    teamApi<{ data: Location[] }>(`/app/organisations/${team.organisation.id}/locations?merchant_id=${team.merchantId}`),
  ]);
  const online = till.items.filter((item) => item.online && !item.archived);
  const mayEdit = can(team, "payments.manage");
  if (!store && !mayEdit) {
    return (
      <div className="flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="bag" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[0.95]">No online store yet</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">An owner or admin can open one here.</p>
      </div>
    );
  }
  return (
    <>
      <Window store={store} online={online} mayEdit={mayEdit} name={till.merchant_name} currency={till.currency} />
      {/* A new form after each save, so it shows what was really kept. */}
      <StoreForm key={JSON.stringify(store)} store={store} locations={locations.filter(({ closed }) => !closed)} mayEdit={mayEdit} />
    </>
  );
}

// Whether customers can order, and what is still missing.
function Window({ store, online, mayEdit, name, currency }: { store: StoreSettings | null; online: Product[]; mayEdit: boolean; name: string; currency: string }) {
  const count = online.length;
  const steps = [
    { done: count > 0, text: count > 0 ? `${count} ${count === 1 ? "item" : "items"} for sale online` : "Choose what to sell online", href: "/till/items" },
    { done: !!store?.hours.length, text: store?.hours.length ? "Opening hours are set" : "Say when you are open" },
    { done: !!(store?.address || store?.location), text: store?.address || store?.location ? "Customers know where to pick up" : "Say where customers pick up" },
  ];
  const complete = steps.every(({ done }) => done);
  const open = !!store?.published;
  return (
    <section aria-label="Your store" className="rise-in grid items-center gap-x-14 gap-y-8 xl:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)]">
      <div className="relative min-w-0">
        <StorePreview name={name} store={store} items={online} currency={currency} />
        <DoorSign open={open} className="absolute -top-2 right-5 w-28 sm:w-40" />
      </div>
      <div className="min-w-0">
        <h2 className="font-display text-[2.1rem] leading-[0.95] text-balance md:text-[2.75rem]">{open ? "Your store is open" : store ? "Your store is closed" : "Your store is not open yet"}</h2>
        {store ? (
          <p className="text-muted-foreground mt-3 break-all">{store.url.replace(/^https?:\/\//, "")}</p>
        ) : (
          <p className="text-muted-foreground mt-3 max-w-md text-pretty">Fill in the page below. Nothing shows to customers until you open it.</p>
        )}
        <ul className="mt-7 divide-y border-y">
          {steps.map(({ done, text, href }) => (
            <li key={text} className={cn("flex items-center gap-3 py-3", !done && "text-muted-foreground")}>
              {done ? (
                <span className="bg-primary text-primary-foreground grid size-6 shrink-0 place-items-center rounded-full">
                  <Check className="size-3.5" aria-hidden />
                </span>
              ) : (
                <CircleDashed className="size-6 shrink-0" aria-hidden />
              )}
              {href ? (
                <Link href={href} className="underline underline-offset-4">
                  {text}
                </Link>
              ) : (
                text
              )}
              {!done && <span className="sr-only">, still to do</span>}
            </li>
          ))}
        </ul>
        {store && (
          <div className="mt-7 flex flex-wrap gap-2">
            {open && (
              <>
                <ShareStore url={store.url} />
                <Button asChild variant="outline" size="lg">
                  <Link href={`/s/${store.slug}`} target="_blank">
                    <ExternalLink /> See it
                  </Link>
                </Button>
              </>
            )}
            {mayEdit && <PublishButton open={open} ready={complete} />}
          </div>
        )}
      </div>
    </section>
  );
}
