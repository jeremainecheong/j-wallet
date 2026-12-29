// A shop's prepaid deals as the dashboard's API returns them. Amounts are integer minor units.
import type { Amount } from "@/lib/billing/types";
import { restMoney } from "./format";

export type Deal = {
  id: string;
  currency: string;
  /** What a customer pays. */
  price: number;
  /** What they get to spend. */
  value: number;
  active: boolean;
  /** Unix seconds. */
  created: number;
  sold: number;
  taken: Amount;
  unspent: Amount;
};

export type Terms = Pick<Deal, "currency" | "price" | "value">;

// What core accepts (ruby/core/packs/deals/app/services/deals/terms.rb).
export const PRICES = { least: 500, most: 50_000 };
export const MOST_ON_OFFER = 4;

export const plain = (amount: number, currency: string) => restMoney(amount, currency).replace(/\.00$/, "");

// "Pay $50, get $55"
export const dealText = ({ price, value, currency }: Terms) => `Pay ${plain(price, currency)}, get ${plain(value, currency)}`;

// What is wrong with the terms, in words the shop can act on. Null when they can go on sale.
export function problemWith({ currency, price, value }: Terms): string | null {
  if (!price || price < PRICES.least || price > PRICES.most) {
    return `Customers can pay between ${plain(PRICES.least, currency)} and ${plain(PRICES.most, currency)}.`;
  }
  if (!value || value <= price) return "Give them more than they pay.";
  if (value * 2 > price * 3) return `The most you can give for ${plain(price, currency)} is ${plain(Math.floor(price * 1.5), currency)}.`;
  return null;
}

// What the bonus costs the shop, as a share of what it sells: $5 on $55 is 9.1% off.
export const costPercent = ({ price, value }: Pick<Deal, "price" | "value">) => Math.round(((value - price) / value) * 1000) / 10;

export function totals(deals: Deal[]) {
  const sum = (pick: (deal: Deal) => number) => deals.reduce((total, deal) => total + pick(deal), 0);
  return { sold: sum((d) => d.sold), taken: sum((d) => d.taken.amount_minor), unspent: sum((d) => d.unspent.amount_minor) };
}
