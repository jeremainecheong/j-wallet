// Calendar days as YYYY-MM-DD, with no clock and no time zone, so adding a day never lands on the wrong one.
const at = (day: string) => new Date(`${day}T00:00:00Z`);
const text = (date: Date) => date.toISOString().slice(0, 10);

export function isDay(value: string | undefined): value is string {
  return !!value && /^\d{4}-\d{2}-\d{2}$/.test(value) && !Number.isNaN(at(value).getTime()) && text(at(value)) === value;
}

export function addDays(day: string, count: number): string {
  const date = at(day);
  date.setUTCDate(date.getUTCDate() + count);
  return text(date);
}

// The same day of another month, or that month's last day when it is shorter.
export function addMonths(day: string, count: number): string {
  const date = at(startOfMonth(day));
  date.setUTCMonth(date.getUTCMonth() + count);
  const last = endOfMonth(text(date));
  const same = `${last.slice(0, 8)}${day.slice(8)}`;
  return same < last ? same : last;
}

export const startOfMonth = (day: string) => `${day.slice(0, 8)}01`;
export const startOfYear = (day: string) => `${day.slice(0, 5)}01-01`;
export const startOfQuarter = (day: string) => addMonths(startOfMonth(day), -((Number(day.slice(5, 7)) - 1) % 3));

export function endOfMonth(day: string): string {
  const date = at(startOfMonth(day));
  date.setUTCMonth(date.getUTCMonth() + 1);
  date.setUTCDate(0);
  return text(date);
}

// Both ends count.
export const daysIn = (from: string, to: string) => Math.round((at(to).getTime() - at(from).getTime()) / 86_400_000) + 1;

export function dayText(day: string, options: Intl.DateTimeFormatOptions = { month: "short", day: "numeric" }): string {
  return at(day).toLocaleDateString("en-US", { ...options, timeZone: "UTC" });
}

// "Dec 1 to 29", "Nov 30 to Dec 29", "Dec 29", with the year when it is not this one.
export function rangeText(from: string, to: string, today: string): string {
  const year = from.slice(0, 4) !== today.slice(0, 4) || to.slice(0, 4) !== today.slice(0, 4);
  const long = (day: string) => dayText(day, { month: "short", day: "numeric", ...(year && { year: "numeric" }) });
  if (from === to) return long(from);
  if (from.slice(0, 7) === to.slice(0, 7)) return `${dayText(from)} to ${Number(to.slice(8))}${year ? `, ${to.slice(0, 4)}` : ""}`;
  return `${from.slice(0, 4) === to.slice(0, 4) ? dayText(from) : long(from)} to ${long(to)}`;
}
