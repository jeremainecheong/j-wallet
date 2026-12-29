import { Suspense } from "react";
import { CheckoutSkeleton, StatusCard } from "@/app/(buyer)/checkout/[orderId]/parts";
import { NotForSale } from "@/app/(buyer)/pay/[code]/NotForSale";
import { EmbeddedCheckout } from "@/components/embed/EmbeddedCheckout";
import { paymentLink } from "@/lib/buyer/paymentLink";

type Params = Promise<{ code: string }>;

export default function EmbeddedLinkPage({ params }: { params: Params }) {
  return (
    <Suspense fallback={<CheckoutSkeleton />}>
      <BuyFromLink params={params} />
    </Suspense>
  );
}

async function BuyFromLink({ params }: { params: Params }) {
  const link = await paymentLink((await params).code);
  if (!link) {
    return (
      <StatusCard art="lost" title="Nothing for sale here">
        Ask the shop for another way to pay.
      </StatusCard>
    );
  }
  return link.availability === "OPEN" ? <EmbeddedCheckout link={link} /> : <NotForSale link={link} />;
}
