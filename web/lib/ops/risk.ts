// Fraud checks in the ops console: queries, result types and the words staff
// read. The facts and their units mirror Risk::Signals in ruby/core/packs/risk.
import { formatMoney } from "./format";

export type RiskReason = { rule: string; points: number; text: string };

export type RiskReviewRow = {
  id: string;
  operation: string;
  status: "OPEN" | "APPROVED" | "DECLINED" | "CLOSED";
  score: number;
  reasons: RiskReason[];
  amountMinor: string;
  currency: string;
  merchantName: string | null;
  tries: number;
  createdAt: string;
  decidedAt: string | null;
  decidedBy: string | null;
};

export type RiskCheck = {
  id: string;
  operation: string;
  action: "ALLOW" | "HOLD" | "BLOCK";
  enforced: boolean;
  reasons: RiskReason[];
  amountMinor: string;
  currency: string;
  outcome: string | null;
  createdAt: string;
};

export type Remember = "buyer" | "merchant" | "card" | "device";

export type RiskReview = RiskReviewRow & {
  buyerId: string | null;
  counterpartyId: string | null;
  merchantId: string | null;
  orderId: string | null;
  referenceId: string | null;
  note: string | null;
  signals: Record<string, number | boolean>;
  rememberable: Remember[];
  earlier: RiskCheck[];
};

export type RiskSummary = {
  waiting: number;
  oldestWaitingAt: string | null;
  checked: number;
  held: number;
  stopped: number;
  degraded: number;
};

export type RiskEntry = { id: string; kind: string; value: string; treatment: "BLOCK" | "TRUST"; note: string; createdBy: string; createdAt: string };
export type RiskCondition = { signal: string; op: string; value: number | boolean };
export type RiskRule = { id: string; name: string; operation: string; conditions: RiskCondition[]; action: string; createdBy: string; createdAt: string };

const ROW = "id operation status score reasons { rule points text } amountMinor currency merchantName tries createdAt decidedAt decidedBy";

export const RISK_PAGE = /* GraphQL */ `
  query RiskPage($view: RiskView!) {
    riskSummary { waiting oldestWaitingAt checked held stopped degraded }
    riskReviews(view: $view) { ${ROW} }
  }
`;

export const RISK_REVIEW = /* GraphQL */ `
  query RiskReviewPage($id: ID!) {
    operator { role }
    riskReview(id: $id) {
      ${ROW} buyerId counterpartyId merchantId orderId referenceId note signals rememberable
      earlier { id operation action enforced reasons { rule points text } amountMinor currency outcome createdAt }
    }
  }
`;

export const RISK_RULES = /* GraphQL */ `
  query RiskRules {
    operator { role }
    riskRules { id name operation conditions action createdBy createdAt }
    riskEntries { id kind value treatment note createdBy createdAt }
  }
`;

export const OPERATIONS: Record<string, string> = {
  card_payment: "Card payment",
  wallet_payment: "Payment from a balance",
  top_up: "Top-up",
  transfer: "Transfer",
  payout: "Payout",
};

export const isPayment = (operation: string) => operation === "card_payment" || operation === "wallet_payment";

// What a check did, for a list of them.
export const ACTIONS: Record<string, string> = { ALLOW: "Let through", HOLD: "Kept waiting", BLOCK: "Stopped" };
export const STATUSES: Record<RiskReviewRow["status"], string> = {
  OPEN: "Waiting",
  APPROVED: "Fine",
  DECLINED: "Fraud",
  CLOSED: "Settled by itself",
};

export const KINDS: Record<string, string> = { buyer: "Customer", merchant: "Shop", card: "Card", device: "Browser", address: "Network" };

type Unit = "money" | "number" | "yes_no";
export const SIGNALS: Record<string, [label: string, unit: Unit]> = {
  amount: ["Amount", "money"],
  account_age_days: ["Days since the customer joined", "number"],
  guest: ["Paying without an account", "yes_no"],
  cards_tried: ["Different cards tried in 10 minutes", "number"],
  declines: ["Cards declined in the last hour", "number"],
  tries_10m: ["Things done in 10 minutes", "number"],
  new_device: ["Browser first used today", "yes_no"],
  people_on_device: ["Customers on this browser today", "number"],
  times_usual: ["Times their usual most", "number"],
  new_recipient: ["Never sent to them before", "yes_no"],
  recipient_age_days: ["Days since the recipient joined", "number"],
  recipient_senders: ["People who sent to the recipient today", "number"],
  card_money_today: ["Added by card today", "money"],
  stopped_today: ["Times stopped today", "number"],
  disputed_before: ["Payments they later said were not theirs", "number"],
  shop_tries_10m: ["Card payments at the shop in 10 minutes", "number"],
  shop_declined_share: ["Share of those declined, in percent", "number"],
  shop_age_days: ["Days since the shop joined", "number"],
  shop_disputes: ["Sales disputed in 30 days", "number"],
  shop_sales: ["Sales in 30 days", "number"],
  shop_top_customer_share: ["Share of sales from one customer, in percent", "number"],
  shop_doubtful_share: ["Share of sales that looked wrong, in percent", "number"],
};

const PERSON = ["amount", "account_age_days", "tries_10m", "new_device", "people_on_device", "times_usual", "stopped_today", "disputed_before"];
const CARD = ["cards_tried", "declines"];
// Which facts there are for each operation; a rule on any other never fires.
export const SIGNALS_OF: Record<string, string[]> = {
  card_payment: [...PERSON, ...CARD, "guest", "shop_tries_10m", "shop_declined_share"],
  wallet_payment: PERSON,
  top_up: [...PERSON, ...CARD],
  transfer: [...PERSON, "new_recipient", "recipient_age_days", "recipient_senders", "card_money_today"],
  payout: ["amount", "times_usual", ...Object.keys(SIGNALS).filter((name) => name.startsWith("shop_") && !["shop_tries_10m", "shop_declined_share"].includes(name))],
};

export function showSignal(name: string, value: number | boolean, currency = "USD"): string {
  const unit = SIGNALS[name]?.[1];
  if (typeof value === "boolean") return value ? "Yes" : "No";
  return unit === "money" ? formatMoney(value, currency) : value.toLocaleString("en-US");
}

export function describeCondition({ signal, op, value }: RiskCondition): string {
  const label = SIGNALS[signal]?.[0] ?? signal;
  if (op === "is") return value ? label : `${label}: no`;
  return `${label} ${op === "at_least" ? "at least" : "at most"} ${showSignal(signal, value)}`;
}

export function describeRule(rule: Pick<RiskRule, "operation" | "conditions" | "action">): string {
  const then = { ALLOW: "let it through", HOLD: "keep it waiting for a person", BLOCK: "stop it" }[rule.action] ?? rule.action;
  const when = rule.conditions.map(describeCondition).map((words) => words[0].toLowerCase() + words.slice(1));
  return `${OPERATIONS[rule.operation]} with ${when.join(" and ")}: ${then}.`;
}

// What pressing each button does, said before it is pressed.
export function consequences(review: Pick<RiskReview, "operation" | "amountMinor" | "currency">) {
  const amount = formatMoney(review.amountMinor, review.currency);
  if (isPayment(review.operation)) {
    return {
      approve: `The shop gets its money, which has been kept back.`,
      decline: `The customer gets ${amount} back and the shop does not keep the sale.`,
    };
  }
  const who = review.operation === "payout" ? "The shop" : "The customer";
  return {
    approve: `Nothing has moved yet. ${who} gets an email, and can do it again for up to ${amount} within three days.`,
    decline: `Nothing has moved, and nothing will. ${who} gets an email, and the same thing is refused for 30 days.`,
  };
}
