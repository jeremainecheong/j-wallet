import { humanize } from "./format";

// Our books in words, for somebody who has not learned the names in them.

type Account = { ownerType: string; ownerName: string | null; purpose: string };

const PLACES: Record<string, string> = {
  "wallet available": "Balance",
  "wallet held": "Kept aside for a payment",
  "wallet owed": "Owed to us",
  "wallet pot": "Savings pot",
  "merchant pending": "Settling, ready in a few days",
  "merchant available": "Ready to pay out",
  "merchant payout_in_transit": "On its way to their bank",
  "merchant reserve": "Kept back for disputes",
  "merchant held": "Held",
  "merchant rewards": "Set aside for their customers' rewards",
  "merchant prepaid": "Paid ahead by their customers",
  "platform fee_revenue": "Our fee",
  "platform subscription_revenue": "Plans that shops pay for",
  "platform stripe_pending": "At Stripe, on its way to us",
  "platform stripe_available": "At Stripe, ready",
  "platform stripe_fees": "What Stripe charged us",
  "platform bank_in_transit": "On its way from a bank",
  "platform refund_in_transit": "Refunds on their way back",
  "platform connect_balances": "At Stripe, for shops",
  "platform disputes_outstanding": "In dispute",
  "platform dispute_losses": "Lost in disputes",
  "platform test_funding": "Test money",
};

const OWNERS: Record<string, string> = { wallet: "Customer", merchant: "Shop", platform: "jwallet" };

export const accountOwner = ({ ownerType, ownerName }: Account) => ownerName ?? OWNERS[ownerType] ?? humanize(ownerType);
export const accountPlace = ({ ownerType, purpose }: Account) => PLACES[`${ownerType} ${purpose}`] ?? humanize(purpose);

const KINDS: Record<string, string> = {
  wallet_payment: "Paid from a balance",
  card_capture: "Paid by card",
  prepaid_spent: "Paid with money paid ahead",
  payment_from_reward: "Paid with a reward",
  reward_earned: "Reward earned",
  reward_taken_back: "Reward taken back",
  stripe_settlement: "Stripe settled it",
  funds_release: "Ready to pay out",
  wallet_refund: "Refund to a balance",
  card_refund_requested: "Refund to a card, sent",
  card_refund_succeeded: "Refund to a card, arrived",
  p2p_transfer: "Sent to somebody",
  card_topup: "Topped up by card",
  bank_topup: "Topped up from a bank",
  payout_initiated: "Payout started",
  payout_transferred: "Payout sent to the bank",
  payout_paid: "Payout arrived",
};

export const journalName = (kind: string) => KINDS[kind] ?? humanize(kind);

// What left some accounts, which has to be what arrived in the others.
export function moved(postings: { amountMinor: string }[]): bigint {
  return postings.reduce((sum, { amountMinor }) => (BigInt(amountMinor) > BigInt(0) ? sum + BigInt(amountMinor) : sum), BigInt(0));
}
