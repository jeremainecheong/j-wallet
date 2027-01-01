import { formatMoney } from "@/lib/money";
import type { Amount, Billing, LimitName, Plan, Rate, Usage } from "./types";

export const money = ({ amount_minor, currency }: Amount) => formatMoney({ amountMinor: String(amount_minor), currency });

// Whole amounts without their zeros: $49, but $49.50.
export const shortMoney = (amount: Amount) => money(amount).replace(/\.00$/, "");

// "3.1% + 30¢"
export function rateText({ bps, fixed }: Rate, currency: string): string {
  const percent = `${bps / 100}%`;
  if (fixed === 0) return percent;
  const small = currency === "USD" && fixed < 100;
  return `${percent} + ${small ? `${fixed}¢` : money({ amount_minor: fixed, currency })}`;
}

// What a month of card payments would cost on a plan: the plan itself, its
// fees, and any payments over the ones it includes.
export function monthlyCost(plan: Plan, volume: number, payments: number): number {
  const fees = Math.round((volume * plan.rates.card.bps) / 10_000) + payments * plan.rates.card.fixed;
  const extra = plan.included_payments === null ? 0 : Math.max(0, payments - plan.included_payments);
  return plan.price.amount_minor + fees + extra * plan.overage_price.amount_minor;
}

export function cheapestPlan(plans: Plan[], volume: number, payments: number): Plan | null {
  return plans.reduce<Plan | null>(
    (best, plan) => (!best || monthlyCost(plan, volume, payments) < monthlyCost(best, volume, payments) ? plan : best),
    null,
  );
}

export type Move = "current" | "subscribe" | "upgrade" | "downgrade" | "keep" | "scheduled";

// What choosing a plan does. Upgrades start now, everything else waits for the
// end of the period that is already paid.
export function moveTo(plan: Plan, billing: Pick<Billing, "plan" | "pending_plan" | "status">): Move {
  if (plan.id === billing.plan.id) return billing.pending_plan ? "keep" : "current";
  if (plan.id === billing.pending_plan?.id) return "scheduled";
  if (billing.status === "free") return "subscribe";
  return plan.price.amount_minor > billing.plan.price.amount_minor ? "upgrade" : "downgrade";
}

export function day(iso: string | null): string {
  if (!iso) return "";
  return new Date(iso).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

export const LIMITS: Record<LimitName, string> = {
  team_members: "Team members",
  api_keys: "API keys",
  webhook_endpoints: "Webhooks",
};

// Every day from the start of the period up to now, quiet ones included.
// Today counts once it has a payment: before that it would look like a crash.
export function usageByDay(usage: Usage, now: Date): { date: string; payments: number; volume: number }[] {
  const known = new Map(usage.days.map((d) => [d.date, d]));
  const end = Math.min(now.getTime(), new Date(usage.to).getTime());
  const days = [];
  for (let at = Date.parse(`${usage.from.slice(0, 10)}T00:00:00Z`); at <= end; at += 86_400_000) {
    const date = new Date(at).toISOString().slice(0, 10);
    days.push({ date, payments: known.get(date)?.payments ?? 0, volume: known.get(date)?.volume_minor ?? 0 });
  }
  if (days.length > 1 && days[days.length - 1].payments === 0) days.pop();
  return days;
}

// Steps for the sales slider: round amounts that grow with the size of the business.
export const SALES_STEPS = [
  1_000, 2_000, 3_000, 5_000, 7_500, 10_000, 15_000, 20_000, 30_000, 50_000, 75_000, 100_000, 150_000, 200_000, 300_000, 500_000,
  750_000, 1_000_000,
];

// Where the slider starts for a shop with no sales yet: the plan it chose
// should look like the choice it was.
export function stepFor(plan: Plan, plans: Plan[], averagePayment: number): number {
  const typical = salesStep(1_000_000);
  const best = (step: number) => cheapestPlan(plans, SALES_STEPS[step] * 100, Math.round((SALES_STEPS[step] * 100) / averagePayment))?.id;
  if (best(typical) === plan.id) return typical;
  const fits = SALES_STEPS.findIndex((_, step) => best(step) === plan.id);
  return fits < 0 ? typical : fits;
}

// "1 x jwallet Growth (at $49.00 / month)" on the invoice is "Growth" here. Older invoices say "J-Wallet".
export const invoiceTitle = (description: string) =>
  description.replace(/^\d+ [x×] /, "").replace(/ \(at .*\)$/, "").replace(/j-?wallet /gi, "");

// The step nearest to what the shop sells, in whole currency.
export function salesStep(volumeMinor: number): number {
  const volume = volumeMinor / 100;
  return SALES_STEPS.reduce((best, step, i) => (Math.abs(step - volume) < Math.abs(SALES_STEPS[best] - volume) ? i : best), 0);
}
