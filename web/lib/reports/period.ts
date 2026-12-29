import { addDays, addMonths, dayText, daysIn, endOfMonth, isDay, startOfMonth, startOfQuarter, startOfYear } from "./days";

export const PERIODS = [
  ["today", "Today"],
  ["yesterday", "Yesterday"],
  ["7d", "Last 7 days"],
  ["30d", "Last 30 days"],
  ["month", "This month"],
  ["last-month", "Last month"],
  ["quarter", "This quarter"],
  ["last-quarter", "Last quarter"],
  ["year", "This year"],
  ["last-year", "Last year"],
] as const;
export type PeriodId = (typeof PERIODS)[number][0] | "custom";
export type Compare = "before" | "year" | "none";

export const USUAL_PERIOD: PeriodId = "30d";
// What the shop can be asked for in one go.
export const LONGEST = 1_100;

export type Month = { id: string; from: string; to: string; over: boolean };

// The calendar month an address asks for, or the last one that is over.
export function readMonth(asked: string | undefined, today: string): Month {
  const known = isDay(`${asked}-01`) && `${asked}-01` <= today;
  const from = known ? `${asked}-01` : addMonths(startOfMonth(today), -1);
  const end = endOfMonth(from);
  return { id: from.slice(0, 7), from, to: end < today ? end : today, over: end < today };
}

export type Period = {
  id: PeriodId;
  from: string;
  to: string;
  compare: Compare;
  against: { from: string; to: string } | null;
  // "in the last 30 days": what follows "Sales".
  label: string;
  // "the 30 days before": what it is measured against.
  than: string;
};

// What the address says, on the shop's own calendar. Anything that makes no sense is the usual period.
export function readPeriod(query: { period?: string; from?: string; to?: string; compare?: string }, today: string): Period {
  const compare: Compare = query.compare === "year" || query.compare === "none" ? query.compare : "before";
  const custom = query.period === "custom" ? customDays(query.from, query.to, today) : null;
  const id = custom ? "custom" : PERIODS.some(([known]) => known === query.period) ? (query.period as PeriodId) : USUAL_PERIOD;
  const [from, to] = custom ?? days(id, today);
  const against = compare === "none" ? null : compare === "year" ? yearBefore(id, from, to) : justBefore(id, from, to);
  return { id, from, to, compare, against, label: label(id, from, to), than: than(id, compare, from, to) };
}

function customDays(from: string | undefined, to: string | undefined, today: string): [string, string] | null {
  if (!isDay(from) || !isDay(to)) return null;
  const [first, last] = from <= to ? [from, to] : [to, from];
  if (first > today) return null;
  const end = last > today ? today : last;
  return daysIn(first, end) > LONGEST ? [addDays(end, 1 - LONGEST), end] : [first, end];
}

function days(id: PeriodId, today: string): [string, string] {
  switch (id) {
    case "today":
      return [today, today];
    case "yesterday":
      return [addDays(today, -1), addDays(today, -1)];
    case "7d":
      return [addDays(today, -6), today];
    case "month":
      return [startOfMonth(today), today];
    case "last-month": {
      const first = addMonths(startOfMonth(today), -1);
      return [first, endOfMonth(first)];
    }
    case "quarter":
      return [startOfQuarter(today), today];
    case "last-quarter": {
      const first = addMonths(startOfQuarter(today), -3);
      return [first, addDays(startOfQuarter(today), -1)];
    }
    case "year":
      return [startOfYear(today), today];
    case "last-year": {
      const first = addMonths(startOfYear(today), -12);
      return [first, addDays(startOfYear(today), -1)];
    }
    default:
      return [addDays(today, -29), today];
  }
}

const MONTHS: Partial<Record<PeriodId, number>> = { month: 1, "last-month": 1, quarter: 3, "last-quarter": 3, year: 12, "last-year": 12 };

// Months are compared with months. A few days are compared with the same weekdays a week earlier, because a Saturday is
// nothing like a Friday. The report itself stops at the same point when the period is not over yet.
function justBefore(id: PeriodId, from: string, to: string) {
  const months = MONTHS[id];
  if (months) return { from: addMonths(from, -months), to: addDays(from, -1) };
  const length = daysIn(from, to);
  const back = Math.max(length, 7);
  return { from: addDays(from, -back), to: addDays(to, -back) };
}

function yearBefore(id: PeriodId, from: string, to: string) {
  if (MONTHS[id]) {
    const whole = id === "month" ? endOfMonth(from) : id.startsWith("last-") ? to : addDays(addMonths(from, MONTHS[id]!), -1);
    return { from: addMonths(from, -12), to: addMonths(whole, -12) };
  }
  return { from: addDays(from, -364), to: addDays(to, -364) };
}

function label(id: PeriodId, from: string, to: string): string {
  if (id === "custom") return from === to ? `on ${dayText(from, { weekday: "long", month: "long", day: "numeric" })}` : "in the days you chose";
  if (id === "today" || id === "yesterday") return id;
  if (id === "7d" || id === "30d") return `in the last ${parseInt(id, 10)} days`;
  if (id === "last-month") return `in ${dayText(from, { month: "long" })}`;
  if (id === "last-quarter") return "last quarter";
  return id === "last-year" ? `in ${from.slice(0, 4)}` : `this ${id}`;
}

function than(id: PeriodId, compare: Compare, from: string, to: string): string {
  if (compare === "year") return "the same days a year earlier";
  const length = daysIn(from, to);
  if (id === "month" || id === "last-month") return "the month before";
  if (id === "quarter" || id === "last-quarter") return "the quarter before";
  if (id === "year" || id === "last-year") return "the year before";
  if (length === 1) return `the ${dayText(from, { weekday: "long" })} before`;
  return length < 7 ? "the same days a week earlier" : `the ${length} days before`;
}

// The address of a view, leaving out what is usual.
export function reportHref(query: Record<string, string | undefined>, path = "/dashboard/reports", period: PeriodId = USUAL_PERIOD): string {
  const usual: Record<string, string> = { period, compare: "before" };
  const kept = Object.entries(query).filter(([key, value]) => value && value !== usual[key]);
  const text = new URLSearchParams(kept as [string, string][]).toString();
  return text ? `${path}?${text}` : path;
}
