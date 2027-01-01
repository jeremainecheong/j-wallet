import type { Metadata } from "next";
import Image from "next/image";
import { Suspense } from "react";
import { NewDealDialog, StopDealDialog } from "@/components/deals/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { Headline, Stage } from "@/components/merchant/Stage";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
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
      <Suspense fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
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
      <div className="rise-in grid items-center gap-x-18 gap-y-8 md:grid-cols-2">
        <div className="bg-shelf relative aspect-[5/4] overflow-hidden rounded-[1.75rem]">
          <Image src="/art/photos/shop-candles.webp" alt="" fill sizes="(min-width: 48rem) 32rem, 100vw" className="object-cover" />
        </div>
        <div>
          <h2 className="font-display text-[2.1rem] leading-[0.95] text-balance md:text-[2.75rem]">Give regulars a reason to stay</h2>
          <p className="text-muted-foreground mt-4 max-w-sm text-pretty">
            Offer $55 for $50. Customers buy it with one tap when they pay, and it is used first on every visit after.
          </p>
        </div>
      </div>
    );
  }
  const manage = can(team, "account.manage");
  const onSale = data.filter((deal) => deal.active);
  const stopped = data.filter((deal) => !deal.active);
  const { sold, taken, unspent } = totals(data);
  const { currency } = data[0];
  return (
    <>
      <Stage aria-label="Sold as deals" className="grid items-start gap-x-12 gap-y-8 p-6 md:p-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.75fr)]">
        <div>
          <Headline
            label="Paid by customers for deals"
            value={restMoney(taken, currency)}
            note={
              sold === 0
                ? "Nobody has bought a deal yet. Customers see it after paying and in their wallet."
                : `${sold.toLocaleString("en-US")} sold. Customers still have ${restMoney(unspent, currency)} to spend with you, and it reaches your balance as they do.`
            }
          />
          {onSale.length >= MOST_ON_OFFER && <p className="text-vault-muted mt-5 text-sm">You can sell {MOST_ON_OFFER} deals at a time. Stop one to add another.</p>}
        </div>
        {onSale.length > 0 && (
          <ul className="grid gap-3 sm:grid-cols-2 max-lg:-mx-3 max-lg:-mb-3" aria-label="Deals on sale">
            {onSale.map((deal, i) => (
              <Tile key={deal.id} deal={deal} colour={COLOURS[i % COLOURS.length]} manage={manage} />
            ))}
          </ul>
        )}
      </Stage>
      {stopped.length > 0 && (
        <section aria-labelledby="stopped" className="rise-in" style={{ "--i": 1 } as React.CSSProperties}>
          <h2 id="stopped" className="font-display mb-5 text-2xl">
            No longer on sale
          </h2>
          <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
            {stopped.map((deal) => (
              <Tile key={deal.id} deal={deal} colour="#eef0ec" manage={manage} />
            ))}
          </ul>
        </section>
      )}
    </>
  );
}

// Paper colours, so a deal looks like something to hand over.
const COLOURS = ["#f7e8ae", "#c6d8e6", "#c9d5c2", "#ecccc0"];

function Tile({ deal, colour, manage }: { deal: Deal; colour: string; manage: boolean }) {
  return (
    <li className="flex min-h-64 flex-col rounded-[1.25rem] p-6 text-[#161a17]" style={{ background: colour }} data-testid={`deal-${deal.price}-${deal.value}`}>
      <div className="flex min-h-9 items-center justify-between gap-3">
        <span className="flex items-center gap-2 text-sm font-medium">
          <span aria-hidden className={deal.active ? "size-2 rounded-full bg-[#00703c]" : "size-2 rounded-full ring-[1.5px] ring-current/60 ring-inset"} />
          {deal.active ? "On sale" : "Stopped"}
        </span>
        {manage && deal.active && <StopDealDialog deal={deal} />}
      </div>
      <p className="font-display mt-5 text-[2rem] leading-[0.94] text-balance">{dealName(deal)}</p>
      {deal.item && <p className="mt-2 text-pretty">{dealText(deal)}</p>}
      <div className="tabular mt-auto flex flex-wrap items-end justify-between gap-x-6 gap-y-2 pt-8">
        <p>
          <span className="block text-2xl font-semibold tracking-tight">{restMoney(deal.taken.amount_minor, deal.currency)}</span>
          {deal.sold.toLocaleString("en-US")} sold
        </p>
        <p>{restMoney(deal.unspent.amount_minor, deal.currency)} still to spend</p>
      </div>
    </li>
  );
}
