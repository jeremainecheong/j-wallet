// What the wallet says about planned payments. Pure functions over what the API answers.
import type { Every, Schedule } from "@/graphql/schedules";
import { dayInWords } from "./bank";
import { sum } from "./split";
import type { Money } from "./money";

const at = (day: string) => {
  const [year, month, date] = day.split("-").map(Number);
  return new Date(year, month - 1, date);
};

// The calendar day where the reader is, as the API writes days.
export const isoDay = (date: Date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;

export function dayAfter(day: string, days: number): string {
  const date = at(day);
  date.setDate(date.getDate() + days);
  return isoDay(date);
}

const ordinal = (n: number) => {
  const end = n % 100 > 10 && n % 100 < 14 ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th");
  return `${n}${end}`;
};

// "Every Friday", "Every other Friday", "On the 1st of every month", "Once, on Mon, Jan 4".
export function rhythm(every: Every, firstOn: string, now = new Date()): string {
  const first = at(firstOn);
  const weekday = first.toLocaleDateString("en-US", { weekday: "long" });
  if (every === "WEEK") return `Every ${weekday}`;
  if (every === "FORTNIGHT") return `Every other ${weekday}`;
  if (every === "ONCE") return `Once, on ${dayInWords(firstOn, now)}`;
  const day = first.getDate();
  return day > 28 ? `Every month, on the ${ordinal(day)} or the last day` : `On the ${ordinal(day)} of every month`;
}

// When it is next: "Today", "Tomorrow" or the day.
export function nextDay(day: string, now = new Date()): string {
  const today = isoDay(now);
  if (day <= today) return "Today";
  if (day === dayAfter(today, 1)) return "Tomorrow";
  return dayInWords(day, now);
}

export const destination = ({ potName, toEmail }: Pick<Schedule, "potName" | "toEmail">) => potName ?? toEmail ?? "A guest wallet";

// The dates from today until a day, that one included, on which a schedule moves money.
function dates({ every, firstOn, nextOn, untilOn }: Schedule, until: string): number {
  if (!nextOn) return 0;
  const last = untilOn && untilOn < until ? untilOn : until;
  if (every === "ONCE") return nextOn <= last ? 1 : 0;
  let count = 0;
  if (every === "MONTH") {
    const first = at(firstOn);
    const start = at(nextOn);
    for (let ahead = 0; ahead < 24; ahead++) {
      const end = new Date(start.getFullYear(), start.getMonth() + ahead + 1, 0).getDate();
      const day = isoDay(new Date(start.getFullYear(), start.getMonth() + ahead, Math.min(first.getDate(), end)));
      if (day > last) break;
      count++;
    }
    return count;
  }
  for (let day = nextOn; day <= last; day = dayAfter(day, every === "WEEK" ? 7 : 14)) count++;
  return count;
}

// What leaves the balance in the next 30 days if every plan goes through.
export function leaving(schedules: Schedule[], currency: string, now = new Date()): Money {
  const until = dayAfter(isoDay(now), 30);
  const amounts = schedules.filter(({ paused }) => !paused).map((schedule) => BigInt(schedule.amount.amountMinor) * BigInt(dates(schedule, until)));
  return { amountMinor: sum(amounts).toString(), currency };
}
