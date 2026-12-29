"use client";

import { useRouter } from "next/navigation";
import type { TillSale } from "@/graphql/tillSales";
import { Checkout } from "../../checkout/[orderId]/Checkout";

export function PaySale({ sale }: { sale: TillSale }) {
  const router = useRouter();
  // The shop cancelled it or its time ran out while it was open here: read it again to say which.
  return <Checkout sale={sale} onClosed={() => router.refresh()} />;
}
