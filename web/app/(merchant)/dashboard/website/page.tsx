import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { NewLinkDialog } from "@/components/links/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { Builder, type ForSale } from "@/components/website/Builder";
import { WooCommerce } from "@/components/website/WooCommerce";
import { WhereToPaste } from "@/components/website/WhereToPaste";
import { merchantApi, type Account, type List, type PaymentLink } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { linkState, priceText } from "@/lib/merchant/paymentLinks";
import { siteOrigin } from "@/lib/origin";

export const metadata: Metadata = { title: "Website" };

// Where a shop's own server finds the merchant API. EDGE_API_URL is our address for it, inside.
const API = process.env.PUBLIC_API_URL ?? "http://localhost:3001";

type Props = { searchParams: Promise<{ link?: string }> };

export default function WebsitePage(props: Props) {
  return (
    <>
      <PageHeader
        title="Website"
        description="Sell on the website you already have. Paste a few lines and people pay without leaving the page."
        actions={
          <Can permission="payments.manage">
            <NewLinkDialog />
          </Can>
        }
      />
      <Soon fallback={<Skeleton className="h-[34rem] rounded-[1.75rem]" />}>
        <WithMerchant>{() => Website(props)}</WithMerchant>
      </Soon>
    </>
  );
}

const buttonLabel = (link: PaymentLink) => (link.amount === null ? link.title.slice(0, 60) : `Buy for ${restMoney(link.amount, link.currency)}`);

async function Website({ searchParams }: Props) {
  const [{ link: asked }, { data }, account, origin] = await Promise.all([
    searchParams,
    merchantApi<List<PaymentLink>>("/v1/payment_links?limit=100"),
    merchantApi<Account>("/v1/account"),
    siteOrigin(),
  ]);
  const links: ForSale[] = data
    .filter((link) => linkState(link) === "selling" || link.id === asked)
    .map((link) => ({ id: link.id, code: new URL(link.url).pathname.split("/").pop()!, title: link.title, price: priceText(link), label: buttonLabel(link) }));
  if (links.length === 0) {
    return (
      <div className="space-y-14">
        <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
          <ArtIcon name="bag" className="mb-5 size-40" />
          <h2 className="font-display text-[2.1rem] leading-[0.95]">First, something to sell</h2>
          <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
            A button sells one thing at one price, or whatever people like to give. Make a payment link for it, and the button appears here.
          </p>
        </div>
        <WooCommerce api={API} />
      </div>
    );
  }
  return (
    <div className="space-y-14">
      <Builder links={links} origin={origin} start={links.find((link) => link.id === asked)?.id ?? links[0].id} />
      {!account.livemode && <TestMode />}
      <section className="space-y-5">
        <h2 className="font-display text-[2.1rem] leading-[0.95]">Where to paste it</h2>
        <WhereToPaste />
      </section>
      <WooCommerce api={API} />
      <section className="flex flex-wrap items-center justify-between gap-x-14 gap-y-5 border-y py-8">
        <div className="max-w-xl">
          <h2 className="text-[1.15rem] font-semibold tracking-tight">Packing orders with your own software?</h2>
          <p className="text-muted-foreground mt-1 text-pretty">
            Every sale is in your orders here. Your server can also hear about each one the moment it is paid, and that message is the one to ship on.
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button asChild variant="outline">
            <Link href="/dashboard/webhooks">Webhooks</Link>
          </Button>
          <Button asChild variant="ghost">
            <Link href="/docs/website">
              Read the guide <ArrowRight />
            </Link>
          </Button>
        </div>
      </section>
    </div>
  );
}

const TRIES = [
  { card: "4242 4242 4242 4242", outcome: "Pays" },
  { card: "4000 0000 0000 3220", outcome: "The bank asks first" },
  { card: "4000 0000 0000 0002", outcome: "Is declined" },
  { card: "4000 0000 0000 0259", outcome: "Pays, then is disputed" },
  { card: "4000 0000 0000 5126", outcome: "Pays, but a refund bounces" },
];

function TestMode() {
  return (
    <section className="bg-accent grid grid-cols-1 gap-x-14 gap-y-8 rounded-[1.75rem] p-6 md:grid-cols-2 md:p-10">
      <div>
        <h2 className="font-display text-[2.1rem] leading-[0.95]">You are in test mode</h2>
        <p className="text-muted-foreground mt-3 max-w-md text-pretty">
          Real cards are refused and no money moves, so put the button on your site and buy from yourself as often as you like. Refund a sale, lose
          one to a decline, answer a dispute: it all plays out as it would for real.
        </p>
      </div>
      <dl className="divide-foreground/10 content-center divide-y text-sm">
        {TRIES.map(({ card, outcome }) => (
          <div key={card} className="flex flex-wrap justify-between gap-x-4 gap-y-0.5 py-2.5">
            <dt className="font-mono">{card}</dt>
            <dd className="text-muted-foreground">{outcome}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
