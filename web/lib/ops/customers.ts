// What the console knows about a buyer or a shop, and the words for it.
// The shapes are ruby/edge_api/app/controllers/ops_customers_controller.rb's
// and the timeline's in ruby/gems/jwallet-ops.
import { disputeReason, disputeStatus, orderStatus, payoutStatus, refundReason } from "@/lib/merchant/words";
import { TIER_LABEL } from "@/lib/identity";
import { featurePath, isFeatureKey } from "./features";
import { formatMoney, humanize, isUuid } from "./format";
import type { TimelineEvent } from "./queries";

export type CustomerKind = "buyer" | "merchant";
export type Amount = { amount_minor: string; currency: string };

export type CustomerMatch = {
  kind: CustomerKind;
  id: string;
  name: string;
  email: string;
  mode: string;
  stopped: boolean;
  matched_on: "email" | "receipt_email" | "name" | "shop_name" | "order_reference" | "number";
  record: { type: string; id: string; amount: Amount | null } | null;
};
export type CustomerSearchResult = { matches: CustomerMatch[]; more: boolean };

export type Stop = { id: string; reason: string; note: string; stopped_by: string; stopped_at: string };
export type CustomerProduct = { product: string; allowed: boolean; reasons: string[]; stops: Stop[] };

export type Customer = {
  kind: CustomerKind;
  id: string;
  name: string;
  email: string;
  details_hidden: boolean;
  may_act: boolean;
  joined_at: string | null;
  last_seen_at: string | null;
  verification: string;
  country: string;
  mode: string;
  balances: (Amount & { bucket: string })[];
  products: CustomerProduct[];
  people: { name: string; email: string; role: string }[];
};

export const KIND_LABEL: Record<CustomerKind, string> = { buyer: "Buyer", merchant: "Shop" };

// A business has a live shop and a test one under the same name.
export const kindLabel = ({ kind, mode }: { kind: CustomerKind; mode: string }) => KIND_LABEL[kind] + (mode ? `, ${mode.toLowerCase()}` : "");

export const isCustomerKind = (kind: string): kind is CustomerKind => kind === "buyer" || kind === "merchant";
export const customerPath = (kind: CustomerKind, id: string) => `/customers/${kind}/${id}`;

// "buyer:<id>", "merchant:<id>" and "feature:<key>", as the audit log writes them.
export function pathOfTarget(target: string | null): string | null {
  const [kind, id] = (target ?? "").split(":");
  if (kind === "feature" && isFeatureKey(id ?? "")) return featurePath(id);
  return isCustomerKind(kind) && isUuid(id) ? customerPath(kind, id) : null;
}

// Buyers may have no name yet, or not even an address.
export const nameOf = (customer: { kind: CustomerKind; name: string; email: string }) =>
  customer.name || customer.email || `${KIND_LABEL[customer.kind]} without a name`;

const RECORDS: Record<string, string> = { card_attempt: "Card payment", topup: "Money added", transfer: "Money sent" };

// Why this customer is in the results, when the name alone does not say.
export function whyFound({ matched_on, record }: Pick<CustomerMatch, "matched_on" | "record">): string | null {
  if (!record) return null;
  const what = RECORDS[record.type] ?? humanize(record.type);
  const amount = record.amount ? ` of ${formatMoney(record.amount.amount_minor, record.amount.currency)}` : "";
  return `${what}${amount}${matched_on === "receipt_email" ? ", receipt sent to that address" : ""}`;
}

type ProductWords = { can: string; stopped: string; effect: string; stop: string };
// can: a line on what they may do. effect: what stopping it does to them.
const PRODUCTS: Record<string, ProductWords> = {
  top_up: {
    can: "Add money",
    stop: "Stop adding money",
    stopped: "Adding money is stopped",
    effect: "They cannot add money to their wallet. Money already there stays, and they can still pay shops with it.",
  },
  send_money: {
    can: "Send money to people",
    stop: "Stop sending money",
    stopped: "Sending money is stopped",
    effect: "They cannot send money to other people. They can still receive it and pay shops.",
  },
  accept_payments: {
    can: "Take payments",
    stop: "Stop taking payments",
    stopped: "Taking payments is stopped",
    effect: "New orders are refused and buyers cannot pay this shop. Refunds and disputes carry on.",
  },
  receive_payouts: {
    can: "Get paid out",
    stop: "Stop payouts",
    stopped: "Payouts are stopped",
    effect: "Money stays in their balance and is not sent to their bank. They can still take payments.",
  },
};
export const productWords = (product: string): ProductWords =>
  PRODUCTS[product] ?? { can: humanize(product), stop: `Stop ${product}`, stopped: `${humanize(product)} is stopped`, effect: "" };

// The reasons core accepts. The customer may be told which one it was.
export const STOP_REASONS = [
  { value: "unusual_activity", label: "Unusual activity" },
  { value: "account_review", label: "We are reviewing the account" },
  { value: "reported", label: "Somebody reported them" },
  { value: "customer_request", label: "They asked for it" },
] as const;
export const stopReason = (reason: string) => STOP_REASONS.find((r) => r.value === reason)?.label ?? humanize(reason);

const BLOCKERS: Record<string, string> = {
  verification_required: "they have not said who they are yet",
  no_connected_account: "they have not set up payouts",
  requirements_past_due: "Stripe is waiting for details from them",
  payouts_disabled: "Stripe has not switched payouts on",
  capability_transfers_inactive: "Stripe has not approved the account",
  capability_transfers_pending: "Stripe is still checking the account",
};

// What else is in the way, besides anything staff stopped.
export function blockers(reasons: string[]): string | null {
  const words = [...new Set(reasons.map((r) => BLOCKERS[r] ?? (r.startsWith("stripe_disabled:") ? "Stripe has paused the account" : humanize(r).toLowerCase())))];
  const line = words.join(", ");
  return line ? `${line.charAt(0).toUpperCase()}${line.slice(1)}.` : null;
}

const VERIFICATION: Record<string, { label: string; tone: string }> = {
  UNVERIFIED: { label: "Identity not checked", tone: "created" },
  BASIC: { label: "Name on file", tone: "authorized" },
  NOT_SUBMITTED: { label: "Not applied yet", tone: "created" },
  ACCOUNT_PENDING: { label: "Application started", tone: "pending" },
  VERIFICATION_PENDING: { label: "Being checked", tone: "pending" },
  ACTION_REQUIRED: { label: "Details missing", tone: "pending" },
  RESTRICTED: { label: "Restricted by Stripe", tone: "failed" },
  REJECTED: { label: "Turned down", tone: "failed" },
};
export const verificationWords = (kind: CustomerKind, verification: string) =>
  VERIFICATION[verification] ?? { label: verification === "VERIFIED" ? (kind === "buyer" ? "Identity checked" : TIER_LABEL.VERIFIED) : humanize(verification), tone: verification === "VERIFIED" ? "completed" : "created" };

const BUCKETS: Record<string, string> = {
  wallet: "In their wallet",
  savings: "In their savings pots",
  owed: "They owe us",
  available: "Ready to pay out",
  pending: "Clearing",
  held: "Set aside for a dispute or review",
  reserved: "Kept in reserve",
  rewards: "Set aside for buyers' rewards",
};
export const bucketLabel = (bucket: string) => BUCKETS[bucket] ?? humanize(bucket);

// ---- the timeline --------------------------------------------------------

export const TIMELINE_GROUPS = [
  { group: null, label: "Everything" },
  { group: "PAYMENTS", label: "Payments" },
  { group: "REFUNDS", label: "Refunds" },
  { group: "DISPUTES", label: "Disputes" },
  { group: "PAYOUTS", label: "Payouts", only: "merchant" },
  { group: "ACCOUNT", label: "Account" },
] as const;

export type EventWords = {
  title: string;
  // The state it is in now, for a badge; absent when the title says it all.
  status?: { code: string; label: string };
  detail?: string;
  // Money towards (+) or away from (-) the customer; plain when neither yet.
  sign: "+" | "-" | "";
};

const PAID: Record<string, string> = {
  succeeded: "Paid",
  captured: "Paid",
  refunded: "Refunded",
  partially_refunded: "Partly refunded",
  authorized: "Approved, not charged yet",
  capture_requested: "Being charged",
  cancel_requested: "Being released",
  canceled: "Released, not charged",
  declined: "Declined",
  failed: "Did not go through",
  requires_action: "Waiting for the buyer",
  pending: "Being paid",
  processing: "On its way from the bank",
  unknown: "Checking with the bank",
};
const paid = (status: string | null) => badge(status, PAID);

function badge(status: string | null, words: Record<string, string> = {}) {
  const code = (status ?? "").toLowerCase();
  return code ? { code, label: words[code] ?? humanize(code) } : undefined;
}

// Whether money moved, so an attempt that failed does not read as spending.
const moved = (status: string | null) => ["SUCCEEDED", "CAPTURED", "COMPLETED", "PAID", "REFUNDED", "PARTIALLY_REFUNDED"].includes((status ?? "").toUpperCase());

// Card processors' codes read well enough as words: "card_declined", "insufficient_funds".
const why = (code: string | null) => (code ? humanize(code) : undefined);

const sentences = (...parts: (string | null | undefined)[]) => parts.filter(Boolean).join(". ") || undefined;

export function describeEvent(event: TimelineEvent, kind: CustomerKind): EventWords {
  // The amount is the money that moved. A shop's reward may have covered more.
  const reward = event.rewardMinor && formatMoney(event.rewardMinor, event.currency);
  const shop = event.merchantName ?? "a shop";
  const gone = kind === "merchant" ? "-" : "+";
  switch (event.type) {
    case "order": {
      // Its refunds are entries of their own.
      const order = orderStatus({ status: (event.status ?? "").toLowerCase() as Parameters<typeof orderStatus>[0]["status"], amount_refunded: 0, refunded: false });
      return { title: event.orderReference || "Order", status: moved(event.status) ? undefined : { code: order.status, label: order.label }, sign: moved(event.status) ? "+" : "" };
    }
    case "wallet_payment":
      return { title: `Paid ${shop} from the wallet`, status: moved(event.status) ? undefined : paid(event.status), detail: sentences(event.orderReference, reward && `Their reward covered ${reward} more`), sign: "-" };
    case "card_payment":
      return {
        title: moved(event.status) ? `Paid ${shop} by card` : `Tried to pay ${shop} by card`,
        status: moved(event.status) ? undefined : paid(event.status),
        detail: sentences(event.orderReference, why(event.reason)),
        sign: moved(event.status) ? "-" : "",
      };
    case "topup":
      return { title: event.status === "RETURNED" ? "Added money, then the bank took it back" : "Added money", status: moved(event.status) || event.status === "RETURNED" ? undefined : paid(event.status), detail: why(event.reason), sign: moved(event.status) ? "+" : "" };
    case "transfer_sent":
      return { title: "Sent money", sign: "-" };
    case "transfer_received":
      return { title: "Received money", sign: "+" };
    case "refund":
      return {
        title: kind === "merchant" ? "Refunded a buyer" : `Refund from ${shop}`,
        status: moved(event.status) ? undefined : badge(event.status, { pending: "On its way", failed: "Did not go through" }),
        detail: sentences(event.reason && refundReason(event.reason), reward && `Another ${reward} went back to the buyer's reward`),
        sign: moved(event.status) ? gone : "",
      };
    case "dispute":
      return {
        title: kind === "merchant" ? "A buyer disputed a payment" : `Disputed a payment to ${shop}`,
        status: { code: (event.status ?? "").toLowerCase(), label: disputeStatus(event.status ?? "", "staff") },
        detail: event.reason ? disputeReason(event.reason) : undefined,
        sign: "",
      };
    case "payout":
      return { title: "Payout to their bank", status: badge(event.status) && { code: (event.status ?? "").toLowerCase(), label: event.status === "PAID" ? "In their bank" : payoutStatus(event.status ?? "") }, detail: why(event.reason), sign: moved(event.status) ? "-" : "" };
    case "identity_check":
      return { title: "Identity check", status: badge(event.status), detail: why(event.reason), sign: "" };
    case "stopped":
      return { title: productWords(event.status ?? "").stopped, detail: event.reason ? stopReason(event.reason) : undefined, sign: "" };
    case "allowed":
      return { title: `${productWords(event.status ?? "").can}: allowed again`, sign: "" };
    default:
      return { title: humanize(event.type), status: badge(event.status), sign: "" };
  }
}

// Where a member of staff follows an event up.
export function eventLink(event: TimelineEvent): { href: string; label: string } | null {
  if (event.type === "dispute") return { href: `/disputes/${event.id}`, label: "Open the dispute" };
  if (event.type === "order" || event.type === "card_payment" || event.type === "identity_check") return null;
  if (event.type === "stopped" || event.type === "allowed") return null;
  return { href: `/ledger?q=${event.id}`, label: "Follow the money" };
}
