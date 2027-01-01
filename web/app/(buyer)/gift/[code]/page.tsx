import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Soon } from "@/components/shell/Soon";
import { Skeleton } from "@/components/ui/skeleton";
import { giftShop } from "@/lib/buyer/giftCard";
import { cn } from "@/lib/utils";
import { CHECKOUT, StatusCard } from "../../checkout/[orderId]/parts";
import { GiveCard } from "./GiveCard";

type Params = Promise<{ code: string }>;

// What a chat app shows when the link is pasted.
export async function generateMetadata({ params }: { params: Params }): Promise<Metadata> {
  const shop = await giftShop((await params).code).catch(() => null);
  if (!shop) return { title: "Gift cards", robots: { index: false } };
  const title = `Gift cards · ${shop.merchantName}`;
  const description = `Give someone money to spend at ${shop.merchantName}. It never runs out.`;
  return { title, description, openGraph: { title, description }, robots: { index: false } };
}

export default function GiftPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className={cn(CHECKOUT, "md:pt-8")}>
        <Soon fallback={<Skeleton className="h-[38rem] rounded-[1.75rem]" aria-label="Loading" />}>
          <Selling params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function Selling({ params }: { params: Params }) {
  const { code } = await params;
  const shop = await giftShop(code);
  if (!shop) {
    return (
      <StatusCard art="gift" title="No gift cards here">
        Check the address, or ask the shop whether it still sells them. Cards bought earlier go on working.
      </StatusCard>
    );
  }
  return <GiveCard code={code} shop={shop} />;
}
