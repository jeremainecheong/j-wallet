// A shop's prepaid deals as the dashboard's API returns them. Amounts are integer minor units.
import type { Amount } from "@/lib/billing/types";
import { restMoney } from "./format";

export type DealItem = { name: string; pieces: number; paid_pieces: number };

export type Deal = {
  id: string;
  currency: string;
  /** What a customer pays. */
  price: number;
  /** What they get to spend. */
  value: number;
  /** The same deal put in things: 10 flat whites for the price of 9. */
  item: DealItem | null;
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

// "Flat white, 10 for the price of 9", or the money alone.
export const dealName = (deal: Terms & { item: DealItem | null }) =>
  deal.item ? `${deal.item.name}, ${deal.item.pieces} for the price of ${deal.item.paid_pieces}` : dealText(deal);

// What some pieces of one price come to.
export const packTerms = ({ currency, one, pieces, paid_pieces }: { currency: string; one: number; pieces: number; paid_pieces: number }): Terms => ({
  currency,
  price: one * paid_pieces,
  value: one * pieces,
});

// What is wrong with a deal put in things, in the same way as problemWith.
export function packProblem({ name, pieces, paid_pieces }: DealItem, one: number, currency: string): string | null {
  if (!name) return "Say what it is, like Flat white.";
  if (!one) return "Enter the price of one.";
  if (!(pieces >= 2 && pieces <= 50)) return "They can get between 2 and 50.";
  if (!(paid_pieces >= 1 && paid_pieces < pieces)) return "They pay for fewer than they get.";
  const terms = packTerms({ currency, one, pieces, paid_pieces });
  if (terms.price < PRICES.least || terms.price > PRICES.most) return `That comes to ${plain(terms.price, currency)}. ${problemWith(terms)}`;
  return problemWith(terms) && "That is more than a third off. Give fewer free.";
}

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
