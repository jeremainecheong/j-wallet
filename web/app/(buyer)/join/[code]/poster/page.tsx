import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PosterSheet, PosterStage } from "@/components/links/PosterSheet";
import { Soon } from "@/components/shell/Soon";
import { subscriptionOffer } from "@/lib/buyer/subscriptionOffer";
import { siteOrigin } from "@/lib/origin";
import { freeDays, planPrice } from "@/lib/subscriptions";

export const metadata: Metadata = { title: "Poster", robots: { index: false } };

export default function JoinPosterPage({ params }: { params: Promise<{ code: string }> }) {
  return (
    <PosterStage>
      <Soon fallback={null}>
        <Poster params={params} />
      </Soon>
    </PosterStage>
  );
}

async function Poster({ params }: { params: Promise<{ code: string }> }) {
  const [offer, origin] = await Promise.all([params.then(({ code }) => subscriptionOffer(code)), siteOrigin()]);
  if (!offer) notFound();
  const { plan } = offer;
  return (
    <PosterSheet
      shop={offer.merchantName}
      title={plan.name}
      price={planPrice(plan)}
      url={`${origin}/join/${plan.code}`}
      call="Scan to join"
      note={`${plan.trialDays > 0 ? `First ${freeDays(plan.trialDays)}. ` : ""}Point your phone camera at the code. End it whenever you like.`}
    />
  );
}
