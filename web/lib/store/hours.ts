// Opening hours as a form edits them: the week's days, each with up to three stretches written as time fields.
import { DAYS, fromField, toField, type Day } from "./times";
import type { Range } from "./types";

export type Stretch = { opens: string; closes: string };
export type Week = Record<Day, Stretch[]>;
export const MAX_STRETCHES = 3;
const USUAL: Stretch = { opens: "08:00", closes: "17:00" };

export const toWeek = (hours: Range[]): Week =>
  Object.fromEntries(DAYS.map((day) => [day, hours.filter((range) => range.day === day).map(({ opens, closes }) => ({ opens: toField(opens), closes: toField(closes) }))])) as Week;

// What another stretch starts out as: the usual day, or the afternoon after what is there.
export function nextStretch(day: Stretch[], usual = USUAL): Stretch {
  const last = day.at(-1);
  if (!last) return usual;
  const closed = fromField(last.closes, true) ?? 1080;
  const opens = Math.min(closed + 60, 1380);
  return { opens: toField(opens), closes: toField(Math.min(opens + 180, 1439)) };
}

// The ranges to save, or the first thing wrong with them.
export function readWeek(text: string): { hours: Range[] } | { error: string } {
  let week: Week;
  try {
    week = JSON.parse(text) as Week;
  } catch {
    return { error: "Enter the opening hours again." };
  }
  const hours: Range[] = [];
  for (const day of DAYS) {
    const stretches = (week[day] ?? []).map((one) => ({ day, opens: fromField(one.opens), closes: fromField(one.closes, true) }));
    if (stretches.some(({ opens, closes }) => opens === null || closes === null)) return { error: "Fill in every opening and closing time." };
    const ranges = (stretches as Range[]).sort((a, b) => a.opens - b.opens);
    if (ranges.some(({ opens, closes }) => closes <= opens)) return { error: "A shop has to close after it opens. Close past midnight by adding the rest to the next day." };
    if (ranges.some(({ opens }, i) => i > 0 && opens <= ranges[i - 1].closes)) return { error: "Two opening times on the same day overlap." };
    hours.push(...ranges);
  }
  return { hours };
}
