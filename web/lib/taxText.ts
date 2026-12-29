// How a price's tax reads at checkout and on a receipt.
import type { TaxLine } from "@/graphql/checkout";
import { formatMoney } from "./money";
import { percent } from "./tax";

type Taxed = { taxes?: TaxLine[]; taxNumber?: string | null };

const charged = ({ taxes = [] }: Taxed) => taxes.filter(({ amount }) => amount.amountMinor !== "0");

// "Includes $0.33 GST and $0.10 Food tax", or null when there is none.
export function taxText(sold: Taxed): string | null {
  const parts = charged(sold).map(({ name, amount }) => `${formatMoney(amount)} ${name}`);
  return parts.length ? `Includes ${new Intl.ListFormat("en", { type: "conjunction" }).format(parts)}` : null;
}

// The one row for tax a shop adds to its prices.
export const taxName = (taxes: { name: string }[]) => (new Set(taxes.map(({ name }) => name)).size === 1 ? taxes[0].name : "Tax");

// added: the tax is not in the prices listed above it.
export function taxRows(sold: Taxed, added = false): [string, string][] {
  const rows = charged(sold).map(({ name, percentPpm, amount }): [string, string] => [`${added ? "" : "Includes "}${name} ${percent(percentPpm)}`, formatMoney(amount)]);
  return rows.length && sold.taxNumber ? [...rows, ["Tax number", sold.taxNumber]] : rows;
}
