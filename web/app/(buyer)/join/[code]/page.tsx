import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Soon } from "@/components/shell/Soon";
import { Skeleton } from "@/components/ui/skeleton";
import { SUBSCRIPTION_OFFER_QUERY } from "@/graphql/subscriptions";
import { subscriptionOffer } from "@/lib/buyer/subscriptionOffer";
import { planPrice } from "@/lib/subscriptions";
import { cn } from "@/lib/utils";
import { CHECKOUT, StatusCard } from "../../checkout/[orderId]/parts";
import { Join } from "./Join";

type Params = Promise<{ code: string }>;

// What a chat app shows when the link is pasted.
export async function generateMetadata({ params }: { params: Params }): Promise<Metadata> {
  const offer = await subscriptionOffer((await params).code).catch(() => null);
  if (!offer) return { title: "Join", robots: { index: false } };
  const title = `${offer.plan.name} · ${offer.merchantName}`;
  const description = offer.plan.description ?? `${planPrice(offer.plan)} at ${offer.merchantName}. End it whenever you like.`;
  return { title, description, openGraph: { title, description }, robots: { index: false } };
}

export default function JoinPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className={cn(CHECKOUT, "md:pt-8")}>
        <Soon fallback={<Skeleton className="h-[34rem] rounded-[1.75rem]" aria-label="Loading" />}>
          <OfferOnSale params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function OfferOnSale({ params }: { params: Params }) {
  const offer = await subscriptionOffer((await params).code);
  if (!offer) {
    return (
      <StatusCard art="calendar" title="Nothing to join here">
        Check the address, or ask the shop for a new link.
      </StatusCard>
    );
  }
  return (
    <>
      <EarlyFetch requests={[{ query: SUBSCRIPTION_OFFER_QUERY, variables: { code: offer.plan.code, currency: offer.plan.price.currency } }]} />
      <Join offer={offer} />
    </>
  );
}
