import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Check, CircleDashed, ExternalLink } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { PublishButton } from "@/components/store/PublishButton";
import { ShareStore } from "@/components/store/ShareStore";
import { StoreForm } from "@/components/store/StoreForm";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { Location } from "@/lib/merchant/locations";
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
      <Suspense fallback={<Skeleton className="h-[40rem] rounded-[2rem]" />}>
        <WithMerchant>{() => Store()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Store() {
  const team = await currentTeam();
  const [{ store }, { items }, { data: locations }] = await Promise.all([
    tillApi<{ store: StoreSettings | null }>("/store", team.merchantId),
    openTill(team.merchantId),
    teamApi<{ data: Location[] }>(`/app/organisations/${team.organisation.id}/locations?merchant_id=${team.merchantId}`),
  ]);
  const online = items.filter((item) => item.online && !item.archived).length;
  const mayEdit = can(team, "payments.manage");
  if (!store && !mayEdit) {
    return (
      <div className="surface flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="pocket" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">No online store yet</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">An owner or admin can open one here.</p>
      </div>
    );
  }
  return (
    <div className="space-y-8">
      <Window store={store} online={online} mayEdit={mayEdit} />
      {/* A new form after each save, so it shows what was really kept. */}
      <StoreForm key={JSON.stringify(store)} store={store} locations={locations.filter(({ closed }) => !closed)} mayEdit={mayEdit} />
    </div>
  );
}

// Whether customers can order, and what is still missing.
function Window({ store, online, mayEdit }: { store: StoreSettings | null; online: number; mayEdit: boolean }) {
  const steps = [
    { done: online > 0, text: online > 0 ? `${online} ${online === 1 ? "item" : "items"} for sale online` : "Choose what to sell online", href: "/till/items" },
    { done: !!store?.hours.length, text: store?.hours.length ? "Opening hours are set" : "Say when you are open" },
    { done: !!(store?.address || store?.location), text: store?.address || store?.location ? "Customers know where to pick up" : "Say where customers pick up" },
  ];
  const complete = steps.every(({ done }) => done);
  const open = !!store?.published;
  return (
    <section aria-label="Your store" className="bg-vault ring-foil relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
      <div className="flex flex-wrap items-start justify-between gap-6">
        <div className="min-w-0">
          <h2 className="font-display text-3xl">{open ? "Your store is open" : "Your store is not open yet"}</h2>
          {store ? (
            <p className="text-vault-muted mt-2 font-mono text-sm break-all">{store.url.replace(/^https?:\/\//, "")}</p>
          ) : (
            <p className="text-vault-muted mt-2 max-w-md text-pretty">Fill in the page below. Nothing shows to customers until you open it.</p>
          )}
          <ul className="mt-5 space-y-2 text-sm">
            {steps.map(({ done, text, href }) => (
              <li key={text} className={cn("flex items-center gap-2.5", !done && "text-vault-muted")}>
                {done ? <Check className="size-4 shrink-0" aria-hidden /> : <CircleDashed className="size-4 shrink-0" aria-hidden />}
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
        </div>
        {store && (
          <div className="flex flex-wrap gap-2">
            {open && (
              <>
                <ShareStore url={store.url} />
                <Button asChild variant="outline" className="border-white/25 bg-transparent hover:bg-white/10 hover:text-vault-foreground">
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
