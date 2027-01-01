import { formatMoney } from "@/lib/money";
import { writeDate } from "@/lib/writers";

// REST amounts are integer minor units with a lowercase currency.
export function restMoney(amount: number | string, currency: string): string {
  return formatMoney({ amountMinor: String(amount), currency: currency.toUpperCase() });
}

// "Dec 29, 2026, 6:32 PM" on the clock of the zone given. UTC says so, since nobody's watch shows it.
// "9:41 AM", for a list that is all about today.
export const hourIn = (at: number, timeZone: string) => writeDate(new Date(at * 1000), "en-US", { hour: "numeric", minute: "2-digit", timeZone });

export function clockTime(seconds: number, timeZone: string): string {
  const text = writeDate(new Date(seconds * 1000), "en-US", { dateStyle: "medium", timeStyle: "short", timeZone });
  return timeZone === "UTC" ? `${text} UTC` : text;
}

// "December 29", for naming a thing by its day; with the year when it may be far off.
export function dayIn(seconds: number, timeZone: string, year = false): string {
  return writeDate(new Date(seconds * 1000), "en-US", { month: "long", day: "numeric", ...(year && { year: "numeric" }), timeZone });
}

export function shortId(id: string): string {
  return id.length > 13 ? `${id.slice(0, 8)}…` : id;
}

/** "1 sale", "1,012 sales". */
export const plural = (count: number, one: string, many = `${one}s`) => `${count.toLocaleString("en-US")} ${count === 1 ? one : many}`;
