"use client";

import { orderReceipt } from "@/app/(merchant)/dashboard/actions";
import { CheckPayment } from "./CheckPayment";

// For the shop that was paid.
export function CheckSale({ orderId }: { orderId: string }) {
  const load = async () => {
    const result = await orderReceipt(orderId);
    if (!result?.ok) throw new Error(result?.error);
    return result.proof;
  };
  return <CheckPayment load={load} className="w-full" />;
}
