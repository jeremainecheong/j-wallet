import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { GiftFace } from "@/components/gifts/GiftFace";
import { SellSwitch } from "@/components/gifts/SellSwitch";
import { ChevronRight } from "@/components/icons";
import { ShareLink } from "@/components/links/ShareLink";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Time } from "@/components/Time";
import { Skeleton } from "@/components/ui/skeleton";
import { restMoney } from "@/lib/merchant/format";
import { standing, type GiftCardsReport, type SoldCard } from "@/lib/merchant/giftCards";
import { siteOrigin } from "@/lib/origin";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Gift cards" };

export default function GiftCardsPage() {
  return (
    <>
      <PageHeader title="Gift cards" description="Every one brings somebody new to your shop, already paid for." />
      <SwitchedOff feature="gift_cards" />
      <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Content() {
  const team = await currentTeam();
  const report = await teamApi<GiftCardsReport>(`/app/organisations/${team.organisation.id}/gift_cards?merchant_id=${team.merchantId}`);
  const manage = can(team, "account.manage");
  const { name } = team.organisation;
  if (!report.enabled && report.sold === 0) return <Start shop={name} manage={manage} />;
  const url = report.enabled && report.code ? `${await siteOrigin()}/gift/${report.code}` : null;
  return (
    <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <div className="min-w-0 space-y-6">
        <Results report={report} />
        {report.cards.length > 0 && (
          <section className="space-y-3">
            <h2 className="px-1 font-medium">Sold</h2>
            <ul className="surface divide-y overflow-hidden" aria-label="Gift cards sold">
              {report.cards.map((card) => (
                <Row key={card.order_id} card={card} currency={report.currency} />
              ))}
            </ul>
            {report.sold > report.cards.length && <p className="text-muted-foreground px-1 text-sm">The {report.cards.length} newest are shown.</p>}
          </section>
        )}
      </div>
      <section aria-label="Your gift page" className="surface space-y-5 p-6">
        <div>
          <h2 className="font-medium">{url ? "Where people buy them" : "Not on sale"}</h2>
          <p className="text-muted-foreground mt-1 text-sm text-pretty">
            {url ? "Put the code by the counter and the link in your profile." : "Cards you have sold go on working. Start again and your page is back at the same address."}
          </p>
        </div>
        {url && <ShareLink url={url} title={`Gift cards for ${name}`} />}
        {manage && <SellSwitch enabled={report.enabled} />}
      </section>
    </div>
  );
}

function Start({ shop, manage }: { shop: string; manage: boolean }) {
  return (
    <div className="surface rise-in grid items-center gap-8 p-6 md:grid-cols-2 md:p-10">
      <GiftFace heading="p" shop={shop} amount="$50.00" note={`To spend at ${shop}, all at once or bit by bit`} toName="Ana" message="Happy birthday! Treat yourself." fromName="Theo" />
      <div>
        <h2 className="font-display text-2xl text-balance">Let your regulars bring somebody</h2>
        <ul className="text-muted-foreground mt-3 list-disc space-y-2 pl-5 text-pretty">
          <li>You get a page that sells them, and a poster for the counter. Buyers need no account.</li>
          <li>They work at your checkout, on your payment links and at the till, with nothing to set up.</li>
          <li>We hold the money and add it to your balance as it is spent. You pay the usual fee once, when a card is sold.</li>
        </ul>
        <div className="mt-6">{manage ? <SellSwitch enabled={false} /> : <p className="text-sm">Ask an owner or an admin to switch them on.</p>}</div>
      </div>
    </div>
  );
}

function Results({ report: { sold, taken, unspent, currency } }: { report: GiftCardsReport }) {
  return (
    <section aria-label="Gift card results" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
      <h2 className="text-vault-muted text-sm">Paid for gift cards</h2>
      <p className="tabular big-text:text-[12vw] mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]">{restMoney(taken.amount_minor, currency)}</p>
      <p className="text-vault-muted mt-3 max-w-md text-sm text-pretty">
        {sold === 0
          ? "Nobody has bought one yet. Show the code where people wait."
          : `${sold.toLocaleString("en-US")} sold. ${restMoney(unspent.amount_minor, currency)} is still on them, and it reaches your balance as it is spent.`}
      </p>
    </section>
  );
}

function Row({ card, currency }: { card: SoldCard; currency: string }) {
  const { status, label, text } = standing(card, currency);
  return (
    <li>
      <Link href={`/dashboard/orders/${card.order_id}`} className="hover:bg-muted/50 focus-visible:ring-ring/50 flex items-center gap-4 px-5 py-4 outline-none focus-visible:ring-[3px] focus-visible:ring-inset md:px-6" data-testid="sold-gift-card">
        <span className="min-w-0 flex-1">
          <span className="flex flex-wrap items-center gap-x-3 gap-y-1 font-medium">
            <span>
              Ends in <span className="font-mono">{card.last4}</span>
            </span>
            <StatusBadge status={status} label={label} />
          </span>
          <span className="text-muted-foreground mt-1 block text-sm">
            Sold <Time at={card.created} />
            {card.claimed && ", saved to a wallet"}
          </span>
        </span>
        <span className="tabular shrink-0 text-right text-sm">
          <span className="block font-semibold">{restMoney(card.value, currency)}</span>
          <span className="text-muted-foreground block">{text}</span>
        </span>
        <ChevronRight className="text-muted-foreground size-4 shrink-0" aria-hidden />
      </Link>
    </li>
  );
}
