import { formatMoney } from "@/lib/money";

// REST amounts are integer minor units with a lowercase currency.
export function restMoney(amount: number | string, currency: string): string {
  return formatMoney({ amountMinor: String(amount), currency: currency.toUpperCase() });
}

export function unixTime(seconds: number | null | undefined): string {
  if (!seconds) return "—";
  return new Date(seconds * 1000).toLocaleString("en-US", { dateStyle: "medium", timeStyle: "short", timeZone: "UTC" }) + " UTC";
}

export function shortId(id: string): string {
  return id.length > 13 ? `${id.slice(0, 8)}…` : id;
}
