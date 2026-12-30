export const SEALED_RECEIPT = `
  query SealedReceipt($orderId: ID, $journalId: ID, $guestToken: String) {
    sealedReceipt(orderId: $orderId, journalId: $journalId, guestToken: $guestToken) { receipt }
  }
`;

export type SealedReceiptData = { sealedReceipt: { receipt: string | null } | null };
