import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Soon } from "@/components/shell/Soon";
import { TILL_BUYER_QUERY } from "@/graphql/tillSales";
import { tillSale } from "@/lib/buyer/tillSale";
import { SalePaid } from "../../checkout/[orderId]/Sale";
import { CHECKOUT, CheckoutSkeleton, StatusCard } from "../../checkout/[orderId]/parts";
import { PaySale } from "./PaySale";

export const metadata: Metadata = { title: "Pay at the counter", robots: { index: false } };

type Params = Promise<{ code: string }>;

// What the code on the till opens: paying for the sale, and afterwards its receipt.
export default function CounterPage({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className={CHECKOUT}>
        <Soon fallback={<CheckoutSkeleton />}>
          <Sale params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}

async function Sale({ params }: { params: Params }) {
  const sale = await tillSale((await params).code);
  if (!sale) {
    return (
      <StatusCard art="receipt" title="No sale here">
        Scan the code on the till again, or ask the shop for a new one.
      </StatusCard>
    );
  }
  switch (sale.status) {
    case "PAID":
      return <SalePaid sale={sale} />;
    case "CANCELLED":
      return (
        <StatusCard art="receipt" title="Sale cancelled">
          {sale.merchantName} cancelled this sale. You were not charged.
        </StatusCard>
      );
    case "EXPIRED":
      return (
        <StatusCard art="receipt" title="This code ran out">
          You were not charged. Ask {sale.merchantName} for a new code.
        </StatusCard>
      );
    default:
      return (
        <>
          <EarlyFetch requests={[{ query: TILL_BUYER_QUERY, variables: { currency: sale.subtotal.currency, code: sale.code } }]} />
          <PaySale sale={sale} />
        </>
      );
  }
}
