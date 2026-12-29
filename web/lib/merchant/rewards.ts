// A shop's rewards as the dashboard's API returns them. Amounts are integer minor units.
import type { RewardProgram } from "@/graphql/rewards";
import type { Amount, Rates } from "@/lib/billing/types";

export type Program = {
  id: string;
  kind: "stamps" | "cashback";
  currency: string;
  every: number | null;
  reward_amount: number | null;
  percent_bps: number | null;
  min_purchase: number;
  expiry_months: number;
  started_at: string;
};

export type RewardsReport = {
  /** null: rewards are off. */
  program: Program | null;
  members: number;
  returning_members: number;
  /** Card payments without an account in the last 30 days whose reward nobody has kept. */
  unclaimed: number;
  /** Set aside for rewards that customers have not used yet. */
  outstanding: Amount;
  last_30_days: { visits: number; sales: Amount; repeat_sales: Amount; cost: Amount; fees_saved: Amount };
  /** The last 12, oldest first. */
  weeks: { starts_on: string; repeat_sales_minor: number; cost_minor: number }[];
  rates: Rates;
};

export type Terms = Omit<Program, "id" | "started_at">;

// The same terms in the shape buyers see, so the preview is the real thing.
export function asBuyersSee(terms: Terms): RewardProgram {
  const money = (amount: number) => ({ amountMinor: String(amount), currency: terms.currency });
  return {
    kind: terms.kind === "stamps" ? "STAMPS" : "CASHBACK",
    every: terms.every,
    rewardAmount: terms.reward_amount === null ? null : money(terms.reward_amount),
    percentBps: terms.percent_bps,
    minPurchase: money(terms.min_purchase),
    expiryMonths: terms.expiry_months,
  };
}

// Before a shop has sales of its own: a coffee and something to eat.
const USUAL_SALE = 800;

// A usual sale, from what the shop has sold.
export function usualSale(report: RewardsReport): number {
  const { visits, sales } = report.last_30_days;
  return visits > 0 && sales.amount_minor > 0 ? Math.max(100, Math.round(sales.amount_minor / visits / 50) * 50) : USUAL_SALE;
}
