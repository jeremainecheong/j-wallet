import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PosterSheet, PosterStage } from "@/components/links/PosterSheet";
import { Soon } from "@/components/shell/Soon";
import { giftShop } from "@/lib/buyer/giftCard";
import { siteOrigin } from "@/lib/origin";
import { plainMoney } from "@/lib/rewards";

export const metadata: Metadata = { title: "Poster", robots: { index: false } };

export default function GiftPosterPage({ params }: { params: Promise<{ code: string }> }) {
  return (
    <PosterStage>
      <Soon fallback={null}>
        <Poster params={params} />
      </Soon>
    </PosterStage>
  );
}

async function Poster({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const [shop, origin] = await Promise.all([giftShop(code), siteOrigin()]);
  if (!shop) notFound();
  return (
    <PosterSheet
      shop={shop.merchantName}
      title="Gift cards"
      price={`From ${plainMoney(shop.least)}`}
      url={`${origin}/gift/${code}`}
      call="Scan to give one"
      note="Point your phone camera at the code. It never runs out, and they can spend it bit by bit."
    />
  );
}
