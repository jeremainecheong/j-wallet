import { minorToDecimal } from "@/lib/ops/format";
import type { Order } from "./api";

const DAY = 86_400;

export const isPaid = (order: Order) => order.status === "completed";

// Which orders each tab of the list shows. An approved order is agreed to but not paid yet, so it still waits.
// An order refunded in part is still a sale, so it is under both Paid and Refunded.
export const ORDER_TABS = [
  { id: "all", label: "All", shows: () => true },
  { id: "paid", label: "Paid", shows: (order: Order) => isPaid(order) && !order.refunded },
  { id: "waiting", label: "Awaiting payment", shows: (order: Order) => order.status === "created" || order.status === "approved" },
  { id: "refunded", label: "Refunded", shows: (order: Order) => Number(order.amount_refunded) > 0 },
  { id: "voided", label: "Cancelled", shows: (order: Order) => order.status === "voided" },
] as const;
export type OrderTab = (typeof ORDER_TABS)[number]["id"];

export function inTab(order: Order, tab: OrderTab): boolean {
  return ORDER_TABS.find((t) => t.id === tab)!.shows(order);
}

// Matches a reference, an id or an amount as it is written: "hm-20", "48.5", "$48.50".
export function matchesOrder(order: Order, query: string): boolean {
  const words = query.trim().toLowerCase();
  if (!words) return true;
  if (order.merchant_reference.toLowerCase().includes(words) || order.id.toLowerCase().startsWith(words)) return true;
  const figure = words.replace(/[$,\s]/g, "");
  return /^\d+(\.\d*)?$/.test(figure) && minorToDecimal(order.amount, order.currency.toUpperCase()).startsWith(figure);
}

export type Collected = {
  days: { start: number; minor: number; orders: number }[];
  minor: number;
  orders: number;
  // How much of it went back since.
  refunded: number;
  // The same number of days before, or null when the list does not reach back that far.
  previousMinor: number | null;
  // False when older orders inside these days were left out of the list.
  complete: boolean;
};

// What the shop's report says was sold on each day, today last. It counts every order, so a shop with more of them than
// one page of the list gets its chart from here.
export type SoldDay = { day: string; minor: number; orders: number; refunds: number };

function fromReport(sold: SoldDay[], count: number): Collected {
  const [before, days] = [sold.slice(-2 * count, -count), sold.slice(-count)];
  const add = (list: SoldDay[], figure: "minor" | "orders" | "refunds") => list.reduce((sum, day) => sum + day[figure], 0);
  return {
    days: days.map(({ day, minor, orders }) => ({ start: Date.parse(day) / 1000, minor, orders })),
    minor: add(days, "minor"),
    orders: add(days, "orders"),
    refunded: Math.abs(add(days, "refunds")),
    previousMinor: before.length === count ? add(before, "minor") : null,
    complete: true,
  };
}

// Paid orders by the UTC day they were created, today last. `more` says the list was cut off at its oldest order.
export function collectedByDay(orders: Order[], currency: string, count: number, now: number, more: boolean, sold?: SoldDay[] | null): Collected {
  if (sold) return fromReport(sold, count);
  const today = Math.floor(now / DAY) * DAY;
  const start = today - (count - 1) * DAY;
  const days = Array.from({ length: count }, (_, i) => ({ start: start + i * DAY, minor: 0, orders: 0 }));
  let previous = 0;
  let refunded = 0;
  let oldest = Infinity;
  for (const order of orders) {
    if (order.created === null) continue;
    oldest = Math.min(oldest, order.created);
    if (!isPaid(order) || order.currency !== currency) continue;
    const day = days[Math.floor((order.created - start) / DAY)];
    if (day) {
      day.minor += Number(order.amount);
      day.orders += 1;
      refunded += Number(order.amount_refunded);
    } else if (order.created < start && order.created >= start - count * DAY) {
      previous += Number(order.amount);
    }
  }
  const reaches = (time: number) => !more || oldest <= time;
  return {
    days,
    minor: days.reduce((sum, day) => sum + day.minor, 0),
    orders: days.reduce((sum, day) => sum + day.orders, 0),
    refunded,
    previousMinor: reaches(start - count * DAY) ? previous : null,
    complete: reaches(start),
  };
}

// "4 min ago", "3 h ago", "2 days ago", then the date.
export function timeAgo(seconds: number | null, now: number): string {
  if (!seconds) return "No date";
  const age = Math.max(0, now - seconds);
  if (age < 60) return "Just now";
  if (age < 3600) return `${Math.floor(age / 60)} min ago`;
  if (age < DAY) return `${Math.floor(age / 3600)} h ago`;
  if (age < 7 * DAY) return `${Math.floor(age / DAY)} day${age < 2 * DAY ? "" : "s"} ago`;
  return dayLabel(seconds);
}

export function dayLabel(seconds: number): string {
  return new Date(seconds * 1000).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
}
