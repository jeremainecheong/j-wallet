// What a store says about time. Everything is on the shop's clock, wherever the customer is.
import type { OpeningHours, StoreFront } from "@/graphql/store";

type Moment = string | number | Date;

export const clock = (at: Moment, timeZone: string) => new Date(at).toLocaleTimeString("en-US", { timeZone, hour: "numeric", minute: "2-digit" });
// "2027-01-31" where the shop is.
export const dateIn = (at: Moment, timeZone: string) => new Date(at).toLocaleDateString("en-CA", { timeZone });

const DAY_MS = 86_400_000;
const noon = (date: string) => new Date(`${date}T12:00:00Z`);

// "Today", "Tomorrow", "Friday" within a week, then "Fri, Jan 9".
export function dayName(date: string, today: string): string {
  const away = Math.round((noon(date).getTime() - noon(today).getTime()) / DAY_MS);
  if (away === 0) return "Today";
  if (away === 1) return "Tomorrow";
  const style: Intl.DateTimeFormatOptions = away > 1 && away < 7 ? { weekday: "long" } : { weekday: "short", month: "short", day: "numeric" };
  return noon(date).toLocaleDateString("en-US", { ...style, timeZone: "UTC" });
}

// "10:45 AM", or "Tomorrow, 10:45 AM" when it is not today.
export function moment(at: Moment, timeZone: string, now: Moment): string {
  const day = dayName(dateIn(at, timeZone), dateIn(now, timeZone));
  return day === "Today" ? clock(at, timeZone) : `${day}, ${clock(at, timeZone)}`;
}

export const minutesUntil = (at: Moment, now: Moment) => Math.ceil((new Date(at).getTime() - new Date(now).getTime()) / 60_000);

// The same in the middle of a sentence: "today", but still "Friday".
export const inline = (day: string) => day.replace(/^(Today|Tomorrow)/, (word) => word.toLowerCase());

type Doors = Pick<StoreFront, "pausedUntil" | "closesAt" | "opensAt" | "timeZone">;

// One line under the shop's name. A closed store may still take orders for later.
export function openText({ pausedUntil, closesAt, opensAt, timeZone }: Doors, now: Moment): string {
  if (pausedUntil) return `Not taking new orders until ${inline(moment(pausedUntil, timeZone, now))}`;
  if (closesAt) return `Open until ${clock(closesAt, timeZone)}`;
  return opensAt ? `Closed. Opens ${inline(moment(opensAt, timeZone, now))}` : "Closed";
}

export const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"] as const;
export type Day = (typeof DAYS)[number];
export const DAY_NAMES: Record<Day, string> = { mon: "Monday", tue: "Tuesday", wed: "Wednesday", thu: "Thursday", fri: "Friday", sat: "Saturday", sun: "Sunday" };

// 480 is "8:00 AM", 1440 is midnight.
export function minuteText(minute: number): string {
  const hour = Math.floor(minute / 60) % 24;
  return `${hour % 12 || 12}:${String(minute % 60).padStart(2, "0")} ${hour < 12 ? "AM" : "PM"}`;
}

// The week as people write it: days in a row with the same hours share a line.
export function weekLines(hours: OpeningHours[]): { days: string; times: string }[] {
  const week = DAYS.map((day) => ({
    day,
    times:
      hours
        .filter((range) => range.day === day)
        .map(({ opens, closes }) => `${minuteText(opens)} to ${minuteText(closes)}`)
        .join(", ") || "Closed",
  }));
  const lines: { from: Day; to: Day; times: string }[] = [];
  for (const { day, times } of week) {
    const last = lines.at(-1);
    if (last?.times === times) last.to = day;
    else lines.push({ from: day, to: day, times });
  }
  return lines.map(({ from, to, times }) => ({ days: from === to ? DAY_NAMES[from] : from === "mon" && to === "sun" ? "Every day" : `${DAY_NAMES[from]} to ${DAY_NAMES[to]}`, times }));
}

// A time field's "08:30" as minutes, and back. Closing at 00:00 means midnight at the end of the day.
export const toField = (minute: number) => `${String(Math.floor(minute / 60) % 24).padStart(2, "0")}:${String(minute % 60).padStart(2, "0")}`;
export function fromField(text: string, closing = false): number | null {
  const match = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(text);
  if (!match) return null;
  const minute = Number(match[1]) * 60 + Number(match[2]);
  return closing && minute === 0 ? 1440 : minute;
}
