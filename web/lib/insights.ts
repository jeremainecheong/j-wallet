// What the wallet says about the money that already moved. Pure functions over the activity list.
import type { ActivityEntry, ActivityKind } from "@/graphql/wallet";
import { formatMoney } from "./money";

export type SpendDay = { key: string; label: string; long: string; spentMinor: bigint };
export type SpendWeek = { days: SpendDay[]; totalMinor: bigint; topShop: string | null; complete: boolean };

const SPENDING: readonly ActivityKind[] = ["ORDER_PAYMENT", "CARD_PAYMENT"];
const DAYS = 7;

// Shop payments over the last seven days, today last. hasOlder says the list was cut off; when it was cut off inside
// the week the total is not the whole story, and complete is false.
export function spendWeek(entries: ActivityEntry[], hasOlder: boolean, now: Date): SpendWeek {
  const days: SpendDay[] = Array.from({ length: DAYS }, (_, i) => {
    const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (DAYS - 1 - i));
    const name = i === DAYS - 1 ? "Today" : i === DAYS - 2 ? "Yesterday" : day.toLocaleDateString("en-US", { weekday: "long" });
    return { key: day.toDateString(), label: day.toLocaleDateString("en-US", { weekday: "narrow" }), long: name, spentMinor: BigInt(0) };
  });
  const byDay = new Map(days.map((day) => [day.key, day]));
  const byShop = new Map<string, bigint>();
  for (const entry of entries) {
    if (!SPENDING.includes(entry.kind)) continue;
    const day = byDay.get(new Date(entry.createdAt).toDateString());
    if (!day) continue;
    const spent = -BigInt(entry.amount.amountMinor);
    day.spentMinor += spent;
    if (entry.merchantName) byShop.set(entry.merchantName, (byShop.get(entry.merchantName) ?? BigInt(0)) + spent);
  }
  const weekStart = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (DAYS - 1));
  const oldest = entries.at(-1);
  return {
    days,
    totalMinor: days.reduce((sum, day) => sum + day.spentMinor, BigInt(0)),
    topShop: [...byShop].sort(([, a], [, b]) => (a < b ? 1 : a > b ? -1 : 0))[0]?.[0] ?? null,
    complete: !hasOlder || (oldest !== undefined && new Date(oldest.createdAt) < weekStart),
  };
}

// People this buyer chose to pay, most recent first. Someone who only sent money in is left out: a stranger could send a
// cent from an address that looks like a friend's and wait to be tapped.
export function recentPeople(entries: ActivityEntry[], limit = 8): string[] {
  const people = new Set<string>();
  for (const { kind, counterpartyEmail } of entries) {
    if (kind === "TRANSFER_SENT" && counterpartyEmail) people.add(counterpartyEmail);
  }
  return [...people].slice(0, limit);
}

// The name on someone's own card, as near as their address gives it: ines.calder@… is Ines Calder.
export const holderName = (email: string) =>
  email
    .split("@")[0]
    .split("+")[0]
    .split(/[._-]+/)
    .filter(Boolean)
    .map((part) => part[0].toUpperCase() + part.slice(1))
    .join(" ");

// The short name under a person's coin. Two people with the same one get their whole address.
export function personLabel(email: string, everyone: string[]): string {
  const name = email.split("@")[0];
  return everyone.some((other) => other !== email && other.split("@")[0].toLowerCase() === name.toLowerCase()) ? email : name;
}

export const ACTIVITY_FILTERS = [
  { id: "all", label: "All", kinds: null },
  { id: "shops", label: "Shops", kinds: [...SPENDING, "PREPAID_PAYMENT"] },
  { id: "people", label: "People", kinds: ["TRANSFER_SENT", "TRANSFER_RECEIVED"] },
  { id: "added", label: "Added", kinds: ["CARD_TOP_UP", "BANK_TOP_UP", "TOP_UP_RETURNED", "OWED_REPAID", "TEST_FUNDS"] },
  { id: "saved", label: "Saved", kinds: ["POT_DEPOSIT", "POT_WITHDRAWAL", "ROUND_UP"] },
  { id: "refunds", label: "Refunds", kinds: ["REFUND", "CARD_REFUND", "PREPAID_REFUND", "PAYMENT_RELEASED"] },
] as const satisfies readonly { id: string; label: string; kinds: readonly ActivityKind[] | null }[];
export type ActivityFilter = (typeof ACTIVITY_FILTERS)[number]["id"];

export const ACTIVITY_TIMES = [
  { id: "any", label: "Any time" },
  { id: "month", label: "This month" },
  { id: "last-month", label: "Last month" },
  { id: "year", label: "This year" },
  { id: "last-year", label: "Last year" },
] as const;
export type ActivityTime = (typeof ACTIVITY_TIMES)[number]["id"];
type Between = { from: Date | null; before: Date | null };

// From the first moment, up to but not including the second, where the person is.
export function activityTime(time: ActivityTime, now: Date): Between {
  const [year, month] = [now.getFullYear(), now.getMonth()];
  if (time === "month") return { from: new Date(year, month, 1), before: null };
  if (time === "last-month") return { from: new Date(year, month - 1, 1), before: new Date(year, month, 1) };
  if (time === "year") return { from: new Date(year, 0, 1), before: null };
  if (time === "last-year") return { from: new Date(year - 1, 0, 1), before: new Date(year, 0, 1) };
  return { from: null, before: null };
}

// Looks through the entries at hand. The whole history is searched by the server.
export function filterActivity(entries: ActivityEntry[], filter: ActivityFilter, search: string, { from, before }: Between = { from: null, before: null }): ActivityEntry[] {
  const kinds: readonly ActivityKind[] | null = ACTIVITY_FILTERS.find((f) => f.id === filter)?.kinds ?? null;
  const words = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
  return entries.filter((entry) => {
    if (kinds && !kinds.includes(entry.kind)) return false;
    if ((from && new Date(entry.createdAt) < from) || (before && new Date(entry.createdAt) >= before)) return false;
    const text = [entry.merchantName, entry.counterpartyEmail, entry.orderReference, entry.note, entry.potName, entry.cardBrand, entry.cardLast4, entry.bankName, entry.bankLast4, formatMoney(entry.amount)]
      .filter(Boolean)
      .join(" ")
      .toLowerCase();
    return words.every((word) => text.includes(word));
  });
}
