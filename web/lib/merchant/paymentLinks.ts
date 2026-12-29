import type { PaymentLink } from "./api";
import { restMoney } from "./format";

export type LinkState = "selling" | "sold_out" | "off";

export function linkState(link: PaymentLink): LinkState {
  if (!link.active) return "off";
  return link.remaining === 0 ? "sold_out" : "selling";
}

export const LINK_STATE_LABEL: Record<LinkState, string> = { selling: "Selling", sold_out: "Sold out", off: "Switched off" };

export function priceText(link: PaymentLink): string {
  if (link.amount !== null) return restMoney(link.amount, link.currency);
  return `Buyer chooses, from ${restMoney(link.minimum ?? 0, link.currency)}`;
}

export const salesText = (count: number) => (count === 0 ? "No sales yet" : `${count} sale${count === 1 ? "" : "s"}`);

// The address as people reach this site, which is not always the one the API was told.
export const publicUrl = (link: PaymentLink, origin: string) => `${origin}${new URL(link.url).pathname}`;

// What the links sold together, in the currency that sold most, best seller first.
export function collectedByLinks(links: PaymentLink[]) {
  const totals = new Map<string, number>();
  for (const link of links) totals.set(link.currency, (totals.get(link.currency) ?? 0) + Number(link.amount_collected));
  const [currency, minor] = [...totals].sort((a, b) => b[1] - a[1])[0] ?? ["usd", 0];
  const ranked = links
    .filter((link) => link.currency === currency && link.sales > 0)
    .sort((a, b) => Number(b.amount_collected) - Number(a.amount_collected));
  return { currency, minor, sales: ranked.reduce((sum, link) => sum + link.sales, 0), ranked, otherCurrencies: totals.size > 1 };
}
