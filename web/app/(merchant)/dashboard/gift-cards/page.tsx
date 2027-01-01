import type { Metadata } from "next";
import Link from "next/link";
import { GiftFace } from "@/components/gifts/GiftFace";
import { SellSwitch } from "@/components/gifts/SellSwitch";
import { ChevronRight } from "@/components/icons";
import { ShareLink } from "@/components/links/ShareLink";
import { WithMerchant } from "@/components/merchant/guard";
import { Headline, Stage } from "@/components/merchant/Stage";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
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
      <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Soon>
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
    <>
      <Results report={report} shop={name} />
      <div className="grid items-start gap-x-18 gap-y-12 xl:grid-cols-[minmax(0,1fr)_19rem]">
        {report.cards.length > 0 && (
          <section className="min-w-0">
            <h2 className="pb-4 text-[1.15rem] font-semibold tracking-tight">Sold</h2>
            <ul className="divide-y border-y" aria-label="Gift cards sold">
              {report.cards.map((card) => (
                <Row key={card.order_id} card={card} currency={report.currency} />
              ))}
            </ul>
            {report.sold > report.cards.length && <p className="text-muted-foreground mt-3 text-sm">The {report.cards.length} newest are shown.</p>}
          </section>
        )}
      <section aria-label="Your gift page" className="space-y-5 max-xl:row-start-1 xl:col-start-2">
        <div>
          <h2 className="text-[1.15rem] font-semibold tracking-tight">{url ? "Where people buy them" : "Not on sale"}</h2>
          <p className="text-muted-foreground mt-1 text-sm text-pretty">
            {url ? "Put the code by the counter and the link in your profile." : "Cards you have sold go on working. Start again and your page is back at the same address."}
          </p>
        </div>
        {url && <ShareLink url={url} title={`Gift cards for ${name}`} />}
        {manage && <SellSwitch enabled={report.enabled} />}
      </section>
      </div>
    </>
  );
}

function Start({ shop, manage }: { shop: string; manage: boolean }) {
  return (
    <div className="rise-in grid items-center gap-x-18 gap-y-10 pt-4 md:grid-cols-2">
      <GiftFace shop={shop} amount="$50.00" toName="Ana" message="Happy birthday! Treat yourself." fromName="Theo" />
      <div>
        <h2 className="font-display text-[2.1rem] leading-[0.95] text-balance md:text-[2.75rem]">Let your regulars bring somebody</h2>
        <ul className="mt-6 divide-y border-y text-pretty *:py-3.5">
          <li>You get a page that sells them, and a poster for the counter. Buyers need no account.</li>
          <li>They work at your checkout, on your payment links and at the till, with nothing to set up.</li>
          <li>We hold the money and add it to your balance as it is spent. You pay the usual fee once, when a card is sold.</li>
        </ul>
        <div className="mt-6">{manage ? <SellSwitch enabled={false} /> : <p className="text-sm">Ask an owner or an admin to switch them on.</p>}</div>
      </div>
    </div>
  );
}

// What came in, and the card people buy.
function Results({ report: { sold, taken, unspent, currency }, shop }: { report: GiftCardsReport; shop: string }) {
  return (
    <Stage aria-label="Gift card results" className="grid items-center gap-x-10 gap-y-8 p-6 md:grid-cols-[minmax(0,1fr)_20rem] md:p-8 md:pr-10">
      <Headline
        label="Paid for gift cards"
        value={restMoney(taken.amount_minor, currency)}
        note={
          sold === 0
            ? "Nobody has bought one yet. Show the code where people wait."
            : `${sold.toLocaleString("en-US")} sold. ${restMoney(unspent.amount_minor, currency)} is still on them, and it reaches your balance as it is spent.`
        }
      />
      <GiftFace shop={shop} amount={restMoney(5_000, currency)} className="max-md:max-w-72" />
    </Stage>
  );
}

function Row({ card, currency }: { card: SoldCard; currency: string }) {
  const { status, label, text } = standing(card, currency);
  return (
    <li>
      <Link href={`/dashboard/orders/${card.order_id}`} className="hover:bg-accent/40 focus-visible:ring-ring/50 flex items-center gap-4 px-0.5 py-4 transition-colors outline-none focus-visible:ring-[3px] focus-visible:ring-inset" data-testid="sold-gift-card">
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
