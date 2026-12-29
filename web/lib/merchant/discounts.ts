// A shop's discount codes as the dashboard's API returns them. Amounts are integer minor units.
import type { Amount } from "@/lib/billing/types";
import { restMoney } from "./format";

export type Discount = {
  id: string;
  code: string;
  kind: "percent" | "amount";
  currency: string;
  percent_bps: number | null;
  amount: number | null;
  min_spend: number;
  max_uses: number | null;
  once_per_customer: boolean;
  active: boolean;
  /** Unix seconds. */
  expires_at: number | null;
  created: number;
  uses: number;
  sales: Amount;
  given: Amount;
};

export type Terms = Pick<Discount, "kind" | "currency" | "percent_bps" | "amount" | "min_spend" | "max_uses" | "once_per_customer">;

// What core accepts (ruby/core/packs/orders/app/services/discounts/terms.rb).
export const CODE = /^[A-Z0-9][A-Z0-9-]{2,19}$/;
export const tidyCode = (typed: string) => typed.replace(/\s/g, "").toUpperCase();

const plain = (amount: number, currency: string) => restMoney(amount, currency).replace(/\.00$/, "");

// "20% off", "$5 off"
export function offText({ kind, percent_bps, amount, currency }: Pick<Terms, "kind" | "percent_bps" | "amount" | "currency">): string {
  return `${kind === "percent" ? `${(percent_bps ?? 0) / 100}%` : plain(amount ?? 0, currency)} off`;
}

// "Orders from $20. Once per customer."
export function rulesText({ min_spend, currency, max_uses, once_per_customer }: Omit<Terms, "kind" | "percent_bps" | "amount">): string {
  const rules = [min_spend > 0 ? `Orders from ${plain(min_spend, currency)}` : "Any order"];
  if (max_uses) rules.push(max_uses === 1 ? "Works once" : `First ${max_uses.toLocaleString("en-US")} orders`);
  if (once_per_customer) rules.push("Once per customer");
  return `${rules.join(". ")}.`;
}

export type State = "active" | "used_up" | "ended";

export function discountState({ active, max_uses, uses }: Pick<Discount, "active" | "max_uses" | "uses">): State {
  if (!active) return "ended";
  return max_uses !== null && uses >= max_uses ? "used_up" : "active";
}

export const STATE_LABEL: Record<State, string> = { active: "Working", used_up: "Used up", ended: "Ended" };

export function totals(discounts: Discount[]) {
  const sum = (pick: (discount: Discount) => number) => discounts.reduce((total, discount) => total + pick(discount), 0);
  return { uses: sum((d) => d.uses), sales: sum((d) => d.sales.amount_minor), given: sum((d) => d.given.amount_minor) };
}

// The last moment of a day from a date field, on this device's clock, in unix seconds.
export function endOfDay(date: string): number | null {
  const [year, month, day] = date.split("-").map(Number);
  if (!year || !month || !day) return null;
  return Math.floor(new Date(year, month - 1, day + 1).getTime() / 1000) - 1;
}
