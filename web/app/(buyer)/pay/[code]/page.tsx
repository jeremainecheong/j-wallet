import type { Metadata } from "next";
import Link from "next/link";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Soon } from "@/components/shell/Soon";
import { Button } from "@/components/ui/button";
import { LINK_BUYER_QUERY } from "@/graphql/paymentLinks";
import { paymentLink } from "@/lib/buyer/paymentLink";
import { formatMoney } from "@/lib/money";
import { Checkout } from "../../checkout/[orderId]/Checkout";
import { CHECKOUT, CheckoutSkeleton, StatusCard } from "../../checkout/[orderId]/parts";
import { NotForSale } from "./NotForSale";

type Params = Promise<{ code: string }>;

// What a chat app shows when the link is pasted.
export async function generateMetadata({ params }: { params: Params }): Promise<Metadata> {
  const link = await paymentLink((await params).code).catch(() => null);
  if (!link) return { title: "Pay", robots: { index: false } };
  const title = `${link.title} · ${link.merchantName}`;
  const description = link.description ?? (link.amount ? `Pay ${formatMoney(link.amount)} to ${link.merchantName}.` : `Pay ${link.merchantName}.`);
  return { title, description, openGraph: { title, description }, robots: { index: false } };
}

export default function PaymentLinkPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className={CHECKOUT}>
        <Soon fallback={<CheckoutSkeleton />}>
          <BuyFromLink params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function BuyFromLink({ params }: { params: Params }) {
  const link = await paymentLink((await params).code);
  if (!link) {
    return (
      <StatusCard art="bag" title="Nothing for sale here">
        Check the address, or ask the shop for a new link.
      </StatusCard>
    );
  }
  if (link.availability !== "OPEN") {
    return (
      <NotForSale
        link={link}
        action={
          <Button asChild variant="outline">
            <Link href="/wallet">Go to your wallet</Link>
          </Button>
        }
      />
    );
  }
  return (
    <>
      <EarlyFetch requests={[{ query: LINK_BUYER_QUERY, variables: { currency: (link.amount ?? link.minimum)?.currency ?? "USD", code: link.code } }]} />
      <Checkout link={link} />
    </>
  );
}
