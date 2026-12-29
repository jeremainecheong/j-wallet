import type { Plan, Rate } from "@/lib/billing/types";

// The public price list, for pages that anyone can read. ruby/core/packs/billing/config/plans.yml is what is charged;
// pricing.test.ts fails when the two differ.
const usd = (amount_minor: number) => ({ amount_minor, currency: "USD" });

export const PRICE_LIST: Plan[] = [
  {
    id: "starter",
    name: "Starter",
    description: "Everything you need to take your first payments.",
    price: usd(0),
    included_payments: null,
    overage_price: usd(0),
    rates: { card: { bps: 330, fixed: 30 }, wallet: { bps: 150, fixed: 0 } },
    limits: { webhook_endpoints: 5, api_keys: 5, team_members: 2 },
  },
  {
    id: "growth",
    name: "Growth",
    description: "Lower rates and room for the whole team.",
    price: usd(4_900),
    included_payments: 5_000,
    overage_price: usd(2),
    rates: { card: { bps: 290, fixed: 30 }, wallet: { bps: 100, fixed: 0 } },
    limits: { webhook_endpoints: 10, api_keys: 15, team_members: 10 },
  },
  {
    id: "scale",
    name: "Scale",
    description: "Our best rates for busy businesses.",
    price: usd(14_900),
    included_payments: 50_000,
    overage_price: usd(1),
    rates: { card: { bps: 290, fixed: 30 }, wallet: { bps: 60, fixed: 0 } },
    limits: { webhook_endpoints: 20, api_keys: 25 },
  },
];

// What Stripe, Square Plus and Shopify Basic all charge for a US card online (checked December 2026).
export const TYPICAL_CARD: Rate = { bps: 290, fixed: 30 };

// What an instant payout costs. Regular ones are free. ruby/core/packs/funds/config/instant_payouts.yml is what is charged;
// merchant/payOut.test.ts fails when the two differ.
export const INSTANT_PAYOUT = { fee_bps: 150, fee_minimum: 50 };

/** What one payment costs the shop, rounded the way core rounds it. */
export const feeOn = (amount: number, { bps, fixed }: Rate) => Math.min(Math.floor((amount * bps + 5_000) / 10_000) + fixed, amount);

/** "7¢" or "$1.23". */
export const cents = (minor: number) => (minor < 100 ? `${minor}¢` : `$${(minor / 100).toFixed(2)}`);

export type Month = {
  /** Sales in minor units. */
  sales: number;
  /** A usual sale in minor units. */
  average: number;
  /** Share of sales paid from a jwallet balance, 0 to 1. */
  balanceShare: number;
};

const feesFor = (volume: number, payments: number, { bps, fixed }: Rate) => (volume * bps) / 10_000 + payments * fixed;

/** A month on a plan: its price, its fees, and any payments over the ones it includes. */
export function monthOn(plan: Plan, { sales, average, balanceShare }: Month): number {
  const payments = sales / average;
  const card = feesFor(sales * (1 - balanceShare), payments * (1 - balanceShare), plan.rates.card);
  const balance = feesFor(sales * balanceShare, payments * balanceShare, plan.rates.wallet);
  const extra = plan.included_payments === null ? 0 : Math.max(0, payments - plan.included_payments);
  return Math.round(plan.price.amount_minor + card + balance + extra * plan.overage_price.amount_minor);
}

/** The same month if every sale went through a card at the usual rate. */
export const monthByCard = ({ sales, average }: Month) => Math.round(feesFor(sales, sales / average, TYPICAL_CARD));

export const bestPlan = (month: Month) => PRICE_LIST.reduce((best, plan) => (monthOn(plan, month) < monthOn(best, month) ? plan : best));
