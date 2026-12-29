import { csv, csvText } from "@/lib/csv";
import { minorToDecimal } from "@/lib/ops/format";

// When someone worked. ended is null while they still do. changed: somebody typed or corrected the times.
export type Shift = { id: string; staff: string; name: string; location: string | null; started: number; ended: number | null; changed: boolean };

// What one person sold and worked in some days. staff is null for a sale nobody typed a PIN for; name is null when they left.
export type PersonReport = {
  staff: string | null;
  name: string | null;
  sales: number;
  amount: number;
  refunded: number;
  // Left on their own sales, and what they get once tips are shared.
  tips: number;
  tips_due: number;
  currency: string;
  seconds: number;
  working: boolean;
};
export type Hours = { people: PersonReport[]; shifts: Shift[] };

export type Span = "week" | "month";

// A week from its Monday or a calendar month, on the shop's own clock.
export function period(now: Date, span: Span, ago: number): { from: number; to: number } {
  const at = (year: number, month: number, day: number) => new Date(year, month, day).getTime() / 1000;
  const [year, month] = [now.getFullYear(), now.getMonth()];
  if (span === "month") return { from: at(year, month - ago, 1), to: at(year, month - ago + 1, 1) };
  const monday = now.getDate() - ((now.getDay() + 6) % 7) - 7 * ago;
  return { from: at(year, month, monday), to: at(year, month, monday + 7) };
}

export function periodName({ from, to }: { from: number; to: number }, span: Span): string {
  const [first, last] = [new Date(from * 1000), new Date(to * 1000 - 1)];
  if (span === "month") return first.toLocaleDateString("en-US", { month: "long", year: "numeric" });
  const day = (date: Date) => date.toLocaleDateString("en-US", { month: "short", day: "numeric" });
  return `${day(first)} to ${day(last)}`;
}

export function duration(seconds: number): string {
  const minutes = Math.floor(seconds / 60);
  const [hours, rest] = [Math.floor(minutes / 60), minutes % 60];
  if (hours === 0) return `${rest} min`;
  return rest === 0 ? `${hours} h` : `${hours} h ${rest} min`;
}

// Nobody works this long: they forgot to clock out.
const TOO_LONG = 14 * 3600;
export const forgotten = (shift: Shift, now: number) => shift.ended === null && now - shift.started > TOO_LONG;

// What a date and time field holds, on this device's clock.
export function toField(seconds: number): string {
  const date = new Date(seconds * 1000);
  const two = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}T${two(date.getHours())}:${two(date.getMinutes())}`;
}

// Back to unix seconds. A field knows only minutes, so a time nobody changed keeps its seconds.
export function fromField(value: string, before?: number | null): number | null {
  if (!value) return null;
  if (before && toField(before) === value) return before;
  const seconds = new Date(value).getTime() / 1000;
  return Number.isFinite(seconds) ? seconds : null;
}

const HEADINGS = ["Name", "Hours", "Sales", "Sold", "Refunded", "Tips on own sales", "Tips to pay out", "Currency"];

export function hoursCsv(people: PersonReport[]): string {
  const rows = people.map((person) => {
    const currency = person.currency.toUpperCase();
    const money = (minor: number) => minorToDecimal(minor, currency);
    return [
      csvText(person.name ?? "Someone who left"),
      (person.seconds / 3600).toFixed(2),
      String(person.sales),
      money(person.amount),
      money(person.refunded),
      money(person.tips),
      money(person.tips_due),
      currency,
    ];
  });
  return csv([HEADINGS, ...rows]);
}
