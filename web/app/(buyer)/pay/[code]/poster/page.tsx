import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PosterSheet, PosterStage } from "@/components/links/PosterSheet";
import { Soon } from "@/components/shell/Soon";
import { paymentLink } from "@/lib/buyer/paymentLink";
import { formatMoney } from "@/lib/money";
import { siteOrigin } from "@/lib/origin";

export const metadata: Metadata = { title: "Poster", robots: { index: false } };

export default function PosterPage({ params }: { params: Promise<{ code: string }> }) {
  return (
    <PosterStage>
      <Soon fallback={null}>
        <Poster params={params} />
      </Soon>
    </PosterStage>
  );
}

async function Poster({ params }: { params: Promise<{ code: string }> }) {
  const [link, origin] = await Promise.all([params.then(({ code }) => paymentLink(code)), siteOrigin()]);
  if (!link) notFound();
  return (
    <PosterSheet
      shop={link.merchantName}
      title={link.title}
      price={link.amount ? formatMoney(link.amount) : "Pay what you like"}
      url={`${origin}/pay/${link.code}`}
      call="Scan to pay"
      note="Point your phone camera at the code. Any card works, no app needed."
    />
  );
}
