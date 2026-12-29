import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Button } from "@/components/ui/button";
import { LINK_BUYER_QUERY, type PaymentLink } from "@/graphql/paymentLinks";
import { paymentLink } from "@/lib/buyer/paymentLink";
import { formatMoney } from "@/lib/money";
import { Checkout } from "../../checkout/[orderId]/Checkout";
import { CheckoutSkeleton, StatusCard } from "../../checkout/[orderId]/parts";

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
      <div className="mx-auto w-full max-w-md">
        <Suspense fallback={<CheckoutSkeleton />}>
          <BuyFromLink params={params} />
        </Suspense>
      </div>
    </BuyerShell>
  );
}

async function BuyFromLink({ params }: { params: Params }) {
  const link = await paymentLink((await params).code);
  if (!link) {
    return (
      <StatusCard art="lost" title="Nothing for sale here">
        Check the address, or ask the shop for a new link.
      </StatusCard>
    );
  }
  if (link.availability !== "OPEN") return <Unavailable link={link} />;
  return (
    <>
      <EarlyFetch requests={[{ query: LINK_BUYER_QUERY, variables: { currency: (link.amount ?? link.minimum)?.currency ?? "USD", code: link.code } }]} />
      <Checkout link={link} />
    </>
  );
}

const WHY = {
  SOLD_OUT: ["Sold out", "has sold every one of these."],
  CLOSED: ["No longer on sale", "has stopped selling this."],
  PAUSED: ["Not taking payments right now", "cannot take payments at the moment. Try again later."],
} as const;

function Unavailable({ link }: { link: PaymentLink & { availability: string } }) {
  const [title, reason] = WHY[link.availability as keyof typeof WHY];
  return (
    <StatusCard
      art="receipt"
      title={title}
      action={
        <Button asChild variant="outline">
          <Link href="/wallet">Go to your wallet</Link>
        </Button>
      }
    >
      <span className="text-foreground font-medium">{link.title}</span>. {link.merchantName} {reason}
    </StatusCard>
  );
}
