import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Soon } from "@/components/shell/Soon";
import { Skeleton } from "@/components/ui/skeleton";
import { giftCard } from "@/lib/buyer/giftCard";
import { cn } from "@/lib/utils";
import { CHECKOUT, StatusCard } from "../../checkout/[orderId]/parts";
import { OpenCard } from "./OpenCard";

type Params = Promise<{ code: string }>;

// The address is the card, so it goes to no other site, and a chat app shows no amount.
export async function generateMetadata({ params }: { params: Params }): Promise<Metadata> {
  const card = await giftCard((await params).code).catch(() => null);
  const title = card ? `A gift card for ${card.merchantName}` : "Gift card";
  const description = "Open it to see what it is worth and what they wrote.";
  return { title, description, openGraph: { title, description }, robots: { index: false, follow: false }, referrer: "no-referrer" };
}

export default function GiftCardPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className={cn(CHECKOUT, "pt-4 md:pt-10")}>
        <Soon fallback={<Skeleton className="h-[30rem] rounded-[1.75rem]" aria-label="Loading" />}>
          <Opened params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function Opened({ params }: { params: Params }) {
  const card = await giftCard((await params).code);
  if (!card) {
    return (
      <StatusCard art="gift" title="There is no gift card here">
        Check that you have the whole address, or ask whoever sent it to you.
      </StatusCard>
    );
  }
  return <OpenCard card={card} />;
}
