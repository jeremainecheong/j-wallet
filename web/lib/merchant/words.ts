// The words a shop reads in place of the codes the API answers with.
import type { Hold, Order } from "./api";

const say = (words: Record<string, string>, code: string) => {
  const plain = code.toLowerCase().replace(/_/g, " ");
  return words[code.toLowerCase()] ?? plain.charAt(0).toUpperCase() + plain.slice(1);
};

const ORDER_STATUS: Record<string, string> = { created: "Not paid yet", approved: "Being paid", completed: "Paid", voided: "Cancelled" };

export function orderStatus(order: Pick<Order, "status" | "amount_refunded" | "refunded">): { status: string; label: string } {
  if (order.refunded) return { status: "refunded", label: "Refunded" };
  if (Number(order.amount_refunded) > 0) return { status: "refunded", label: "Partly refunded" };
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

const DELIVERY_STATUS: Record<string, string> = { pending: "Trying", succeeded: "Received", failed: "Not received", cancelled: "Stopped" };
export const deliveryStatus = (status: string) => say(DELIVERY_STATUS, status);

// What to look at when a shop's server did not take an event. Errors start with the class that raised them.
export function deliveryProblem(status: number | null, error: string | null): string | null {
  if (status !== null) {
    if (status >= 200 && status < 300) return null;
    if (status >= 300 && status < 400) return "Your server sent us to another address. Use the final address, since we do not follow redirects.";
    if (status === 401 || status === 403) return "Your server refused us. Let this address through without a sign-in, and check our signature instead.";
    if (status === 404 || status === 410) return "Nothing answers at this address. Check it for a typing mistake.";
    if (status === 405) return "This address does not accept POST requests.";
    if (status === 400) return "Your server did not accept the event. An old signing secret is the usual reason.";
    return "Something went wrong on your server. Its own log will say what.";
  }
  if (!error) return null;
  if (/non-public address/.test(error)) return "This address is private, so we cannot reach it from the internet.";
  if (/does not resolve/.test(error)) return "We could not find this website. Check the address.";
  if (/SSL|certificate/i.test(error)) return "The site's security certificate is not valid.";
  if (/Timeout|no complete answer/.test(error)) return "Your server took too long. Answer first, then do the slow work.";
  if (/ECONNREFUSED|EHOSTUNREACH|ECONNRESET|EOFError/.test(error)) return "Your server did not take the connection. Is it running?";
  return "We could not reach your server.";
}

const PAYOUT_LINE: Record<string, string> = {
  payment: "Sale",
  refund: "Refund",
  refund_failed: "Refund that did not go through",
  reward: "Set aside for a reward",
  reward_returned: "Reward not used",
  prepaid: "Set aside for a gift card sold",
  prepaid_returned: "Gift card refunded",
  dispute: "Disputed payment",
  dispute_fee: "Dispute fee",
  dispute_released: "Dispute you won",
  hold: "Set aside",
  hold_released: "No longer set aside",
  reserve: "Safety reserve for refunds",
  reserve_released: "Safety reserve, given back",
  payout_returned: "Returned from an earlier payout",
  payout_fee: "Instant payout fee",
  payout_fee_returned: "Instant fee returned",
  kept: "Kept in your balance",
  carried_over: "Left over from an earlier payout",
};
export const payoutLine = (type: string) => say(PAYOUT_LINE, type);

export function holdReason(hold: Pick<Hold, "kind" | "reason">): string {
  if (hold.reason === "dispute") return "A disputed payment";
  if (hold.reason === "rolling reserve") return "Safety reserve for refunds";
  return hold.reason || say({ hold: "Set aside", reserve: "Safety reserve" }, hold.kind);
}
