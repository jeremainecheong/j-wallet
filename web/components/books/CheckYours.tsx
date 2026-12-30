"use client";

import { SEALED_RECEIPT, type SealedReceiptData } from "@/graphql/books";
import { graphql } from "@/lib/graphql";
import { CheckPayment } from "./CheckPayment";

// For who paid, received or moved it: by order, by an entry of their activity, or by the token of a guest's payment.
export function CheckYours({ of, className }: { of: { orderId?: string; journalId?: string; guestToken?: string }; className?: string }) {
  const load = async () => {
    const { sealedReceipt } = await graphql<SealedReceiptData, typeof of>(SEALED_RECEIPT, of);
    return sealedReceipt?.receipt ? JSON.parse(sealedReceipt.receipt) : null;
  };
  return <CheckPayment load={load} className={className} />;
}
