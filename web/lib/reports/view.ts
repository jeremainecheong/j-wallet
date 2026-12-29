import { restMoney } from "@/lib/merchant/format";
import { dayText } from "./days";
import type { Bucket, Figures, Keyed, SalesReport, TaxLine } from "./types";

export const NOWHERE = "00000000-0000-0000-0000-000000000000";

export const CHANNELS: Record<string, string> = { TILL: "Till", STORE: "Online store", LINK: "Payment links", INVOICE: "Invoices", SUBSCRIPTION: "Subscriptions", ONLINE: "Your website" };
export const METHODS: Record<string, string> = { CARD: "Card", WALLET: "jwallet balance", PREPAID: "Gift card or prepaid", REWARD: "Reward" };
const HELD: Record<string, string> = {
  pending: "Settling, ready in a few days",
  available: "Ready to pay out",
  payout_in_transit: "On its way to your bank",
  reserve: "Held back for a dispute",
  rewards: "Set aside for customers' rewards",
  prepaid: "Set aside for gift cards",
};
export const heldText = (purpose: string) => HELD[purpose] ?? "Held";
export const WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];

export const ordersText = (count: number) => `${count === 0 ? "No" : count.toLocaleString("en-US")} ${count === 1 ? "order" : "orders"}`;

export function hourText(hour: number): string {
  const twelve = hour % 12 || 12;
  return `${twelve} ${hour % 24 < 12 ? "AM" : "PM"}`;
}

// What one point of a chart is called.
export function bucketText(bucket: Bucket, key: string, long = false): string {
  if (bucket === "hour") return hourText(Number(key));
  if (bucket === "week") return long ? `the week of ${dayText(key)}` : dayText(key);
  if (bucket === "month") return dayText(key, { month: long ? "long" : "short", year: "numeric" });
  return long ? dayText(key, { weekday: "long", month: "short", day: "numeric" }) : dayText(key);
}

// The points of the chart, and the ones they are compared with. A day is shown from the first hour with a sale on either
// day to the last one; today stops at now, because an hour that has not come yet is not an hour without sales.
export function points(report: SalesReport, now: Date): { times: Keyed[]; before: Keyed[] } {
  const all = { times: report.times, before: report.before?.times ?? [] };
  if (report.bucket !== "hour") return all;
  const sold = [...all.times, ...all.before].filter((time) => time.sales !== 0 || time.refunds !== 0).map((time) => Number(time.key));
  const hour = report.to === report.today ? Number(now.toLocaleString("en-US", { hour: "2-digit", hourCycle: "h23", timeZone: report.time_zone })) : 23;
  const first = Math.min(...sold, Math.max(0, hour - 1));
  const last = report.to === report.today ? hour : Math.max(...sold, first + 1);
  return { times: all.times.slice(first, last + 1), before: all.before.slice(first, last + 1) };
}

// How much more or less than before, in two parts so the first can stand out. From very little, a percentage only sounds
// dramatic, so it says what it grew from.
export function change(now: number, was: number, currency: string, than: string): [string, string] {
  if (was <= 0) return now > 0 ? ["Up from nothing", than] : ["Nothing", `${than} either`];
  const percent = Math.round(((now - was) / was) * 100);
  if (percent > 200) return [`Up from ${restMoney(was, currency)}`, than];
  if (percent === 0) return ["About the same", `as ${than}`];
  return [percent > 0 ? `${percent}% more` : `${-percent}% less`, `than ${than}`];
}

export type StatementLine = { key: keyof Figures; label: string; amount: number; before: number | null; from: number; to: number; total?: boolean };

const COSTS = [
  ["refunds", "Refunds"],
  ["rewards", "Paid with rewards"],
  ["prepaid", "Paid with gift cards sold earlier"],
  ["fees", "jwallet fees"],
  ["disputes", "Disputes"],
] as const;

// From what was sold down to what the shop keeps. from and to place a line's bar between nothing and all the sales.
// Costs that never came up are left out, except the two every shop looks for.
export function statement(now: Figures, before: Figures | null): StatementLine[] {
  const top = Math.max(now.sales, now.kept, 1);
  const place = (amount: number) => Math.min(1, Math.max(0, amount / top));
  const lines: StatementLine[] = [{ key: "sales", label: "Sales", amount: now.sales, before: before?.sales ?? null, from: 0, to: place(now.sales), total: true }];
  let left = now.sales;
  const step = (key: keyof Figures, label: string, amount: number, was: number | null) => {
    const next = left + amount;
    lines.push({ key, label, amount, before: was, from: place(Math.min(left, next)), to: place(Math.max(left, next)) });
    left = next;
  };
  for (const [key, label] of COSTS) {
    if (now[key] === 0 && !before?.[key] && key !== "refunds" && key !== "fees") continue;
    step(key, label, -now[key], before && -before[key]);
  }
  if (now.other !== 0 || before?.other) step("other", "Other changes", now.other, before && before.other);
  return [...lines, { key: "kept", label: "You keep", amount: now.kept, before: before?.kept ?? null, from: 0, to: place(now.kept), total: true }];
}

export type Heat = { hours: number[]; cells: Map<string, { orders: number; sales: number }>; most: number; busiest: { weekday: number; hour: number } | null };

// The hours something was sold in, first to last, and the busiest one of the week.
export function heat(week: SalesReport["week"]): Heat {
  const cells = new Map(week.map(({ key, orders, sales }) => [key, { orders, sales }]));
  const hours = week.map(({ key }) => Number(key.split(" ")[1]));
  const first = Math.min(...hours);
  const top = week.reduce<SalesReport["week"][number] | null>((best, cell) => (!best || cell.orders > best.orders || (cell.orders === best.orders && cell.sales > best.sales) ? cell : best), null);
  const [weekday, hour] = top ? top.key.split(" ").map(Number) : [];
  return {
    cells,
    hours: week.length ? Array.from({ length: Math.max(...hours) - first + 1 }, (_, i) => first + i) : [],
    most: top?.orders ?? 0,
    busiest: top ? { weekday, hour } : null,
  };
}

// What is owed to the tax office, and the taxed sales it is on, both after refunds.
export function taxDue(taxes: TaxLine[]): { tax: number; net: number; refunded: number } {
  const taxed = taxes.filter(({ name }) => name !== "");
  const add = (of: (line: TaxLine) => number) => taxed.reduce((sum, line) => sum + of(line), 0);
  return { tax: add((line) => line.tax - line.tax_refunded), net: add((line) => line.sales - line.tax - line.refunds + line.tax_refunded), refunded: add((line) => line.tax_refunded) };
}
