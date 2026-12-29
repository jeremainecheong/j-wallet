// The words a shop reads in place of the codes the API answers with.
import type { Hold, Order } from "./api";

const say = (words: Record<string, string>, code: string) => {
  const plain = code.toLowerCase().replace(/_/g, " ");
  return words[code.toLowerCase()] ?? plain.charAt(0).toUpperCase() + plain.slice(1);
};

const ORDER_STATUS: Record<string, string> = { created: "Not paid yet", approved: "Being paid", completed: "Paid", voided: "Cancelled" };

// refunded: how much of the order went back, in minor units.
export function orderStatus(order: Pick<Order, "status" | "amount">, refunded = BigInt(0)): { status: string; label: string } {
  if (order.status === "completed" && refunded >= BigInt(order.amount)) return { status: "refunded", label: "Refunded" };
  if (order.status === "completed" && refunded > BigInt(0)) return { status: "refunded", label: "Partly refunded" };
  return { status: order.status, label: say(ORDER_STATUS, order.status) };
}

const CARD_STATUS: Record<string, string> = {
  authorized: "Approved, not charged yet",
  capture_requested: "Charging the card",
  captured: "Charged",
  cancel_requested: "Releasing the card",
  canceled: "Released",
  requires_action: "Waiting for the buyer",
  unknown: "Checking with the bank",
};
export const cardStatus = (status: string) => say(CARD_STATUS, status);

const REFUND_REASON: Record<string, string> = { requested_by_customer: "The buyer asked", duplicate: "Paid twice", fraudulent: "Not made by the cardholder" };
export const refundReason = (reason: string) => say(REFUND_REASON, reason);

const DISPUTE_REASON: Record<string, string> = {
  fraudulent: "Buyer does not recognise it",
  product_not_received: "Never arrived",
  product_unacceptable: "Not as described",
  duplicate: "Charged twice",
  credit_not_processed: "Refund never came",
  subscription_canceled: "Already cancelled",
  unrecognized: "Buyer does not recognise it",
  general: "Other",
};
export const disputeReason = (reason: string) => say(DISPUTE_REASON, reason);

const DISPUTE_STATUS: Record<string, string> = {
  needs_response: "Answer needed",
  warning_needs_response: "Answer needed",
  under_review: "The bank is deciding",
  warning_under_review: "The bank is deciding",
  warning_closed: "Closed, you keep the money",
  won: "You won",
  lost: "You lost",
  accepted: "You accepted it",
};
// Staff read the same dispute about somebody else's money.
type Reader = "shop" | "staff";
const DISPUTE_STATUS_STAFF: Record<string, string> = { warning_closed: "Closed, the shop keeps the money", won: "Shop won", lost: "Shop lost", accepted: "Shop accepted it" };
export const disputeStatus = (status: string, reader: Reader = "shop") => say(reader === "staff" ? { ...DISPUTE_STATUS, ...DISPUTE_STATUS_STAFF } : DISPUTE_STATUS, status);

const DISPUTE_MONEY: Record<string, string> = {
  hold: "Set aside while the bank decides",
  withdrawal: "Taken by the bank",
  fee: "Dispute fee",
  reinstatement: "Returned to you",
  hold_release: "No longer set aside",
  loss: "Lost",
};
export const disputeMoney = (kind: string, reader: Reader = "shop") =>
  reader === "staff" && kind.toLowerCase() === "reinstatement" ? "Returned to the shop" : say(DISPUTE_MONEY, kind);

const PAYOUT_STATUS: Record<string, string> = { pending: "Getting ready", in_transit: "On its way", transferred: "On its way", paid: "In your bank", released: "Returned to balance" };
export const payoutStatus = (status: string) => say(PAYOUT_STATUS, status);

const PAYOUT_LINE: Record<string, string> = {
  funds_release: "Sales that cleared",
  funds_hold: "Money set aside",
  funds_hold_release: "Money no longer set aside",
  card_refund_requested: "Refund to a card",
  card_refund_failed: "Refund that did not go through",
  wallet_refund: "Refund to a wallet",
  payout_released: "Returned from an earlier payout",
  payout_failed: "Returned from an earlier payout",
  dispute_fee: "Dispute fee",
  dispute_withdrawal: "Dispute, taken by the bank",
  dispute_reinstatement: "Dispute won, money returned",
  payout_remainder: "Left over from an earlier payout",
  payout_fee_returned: "Instant fee returned",
  subscription_invoice: "Your plan",
};
export const payoutLine = (kind: string) => say(PAYOUT_LINE, kind);

export function holdReason(hold: Pick<Hold, "kind" | "reason">): string {
  if (hold.reason === "dispute") return "A disputed payment";
  if (hold.reason === "rolling reserve") return "Safety reserve for refunds";
  return hold.reason || say({ hold: "Set aside", reserve: "Safety reserve" }, hold.kind);
}
