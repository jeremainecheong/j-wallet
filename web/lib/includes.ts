// What a plan gives people to use at the counter, in words: "1 coffee a day", "3 classes left this month".
import type { Period } from "./subscriptions";

export type Includes = { name: string; count: number; every: "day" | "period" };

export function plural(name: string): string {
  // "bag of beans" is counted by its bags.
  const of = name.indexOf(" of ");
  if (of > 0) return plural(name.slice(0, of)) + name.slice(of);
  if (/(s|x|z|ch|sh)$/i.test(name)) return `${name}es`;
  if (/[^aeiou]y$/i.test(name)) return `${name.slice(0, -1)}ies`;
  return `${name}s`;
}

export const counted = (count: number, name: string) => `${count} ${count === 1 ? name : plural(name)}`;

// "1 coffee a day", "8 classes a month", "2 boxes every 3 months".
export function includesText({ name, count, every }: Includes, { unit, count: periods }: Period): string {
  const often = every === "day" ? "a day" : periods === 1 ? `a ${unit.toLowerCase()}` : `every ${periods} ${unit.toLowerCase()}s`;
  return `${counted(count, name)} ${often}`;
}

// "today", "this month", or "for now" where a period has no name.
const now = ({ every }: Includes, { unit, count }: Period) => (every === "day" ? "today" : count === 1 ? `this ${unit.toLowerCase()}` : "for now");

export function leftText(left: number, includes: Includes, period: Period): string {
  return `${left === 0 ? `No ${plural(includes.name)}` : counted(left, includes.name)} left ${now(includes, period)}`;
}

// What the button and its card call the next one: "today's coffee", or "a class".
export function nextOne({ name, count, every }: Includes): string {
  if (every === "day" && count === 1) return `today's ${name}`;
  return `${/^[aeiou]/i.test(name) ? "an" : "a"} ${name}`;
}
