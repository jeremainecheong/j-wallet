import type { Metadata } from "next";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { NewDealDialog, StopDealDialog } from "@/components/deals/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Skeleton } from "@/components/ui/skeleton";
import { dealName, dealText, MOST_ON_OFFER, totals, type Deal } from "@/lib/merchant/deals";
import { restMoney } from "@/lib/merchant/format";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Deals" };

export default function DealsPage() {
  return (
    <>
      <PageHeader
        title="Deals"
        description="Regulars pay up front, get a little extra, and spend it at your shop."
        actions={
          <Can permission="account.manage">
            <NewDealDialog />
          </Can>
        }
      />
      <SwitchedOff feature="deals" />
      <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
        <WithMerchant>{() => Deals()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Deals() {
  const team = await currentTeam();
  const { data } = await teamApi<{ data: Deal[] }>(`/app/organisations/${team.organisation.id}/deals?merchant_id=${team.merchantId}`);
  if (data.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="wallet" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Give regulars a reason to stay</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Offer $55 for $50. Customers buy it with one tap when they pay, and it is used first on every visit after.
        </p>
      </div>
    );
  }
  const manage = can(team, "account.manage");
  return (
    <>
      <Results deals={data} />
      <ul className="surface rise-in divide-y overflow-hidden" style={{ "--i": 1 } as React.CSSProperties} aria-label="Deals">
        {data.map((deal) => (
          <Row key={deal.id} deal={deal} manage={manage} />
        ))}
      </ul>
      {data.filter((deal) => deal.active).length >= MOST_ON_OFFER && (
        <p className="text-muted-foreground px-1 text-sm">You can sell {MOST_ON_OFFER} deals at a time. Stop one to add another.</p>
      )}
    </>
  );
}

function Results({ deals }: { deals: Deal[] }) {
  const { sold, taken, unspent } = totals(deals);
  const { currency } = deals[0];
  return (
    <section aria-label="Sold as deals" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
      <h2 className="text-vault-muted text-sm">Paid by customers for deals</h2>
      <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]">{restMoney(taken, currency)}</p>
      <p className="text-vault-muted mt-3 max-w-md text-sm text-pretty">
        {sold === 0
          ? "Nobody has bought a deal yet. Customers see it after paying and in their wallet."
          : `${sold.toLocaleString("en-US")} sold. Customers still have ${restMoney(unspent, currency)} to spend with you, and it reaches your balance as they do.`}
      </p>
    </section>
  );
}

function Row({ deal, manage }: { deal: Deal; manage: boolean }) {
  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-3 px-5 py-4 md:px-6" data-testid={`deal-${deal.price}-${deal.value}`}>
      <div className="min-w-0 flex-1 basis-52">
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 font-medium">
          {dealName(deal)}
          <StatusBadge status={deal.active ? "active" : "ended"} label={deal.active ? "On sale" : "Stopped"} />
        </p>
        <p className="text-muted-foreground tabular mt-1 text-sm">{deal.item ? `${dealText(deal)}. ` : ""}
          {restMoney(deal.unspent.amount_minor, deal.currency)} still to spend</p>
      </div>
      <div className="text-sm md:text-right">
        <p className="tabular font-semibold">{restMoney(deal.taken.amount_minor, deal.currency)}</p>
        <p className="text-muted-foreground tabular">{deal.sold.toLocaleString("en-US")} sold</p>
      </div>
      {manage && deal.active && <StopDealDialog deal={deal} />}
    </li>
  );
}
