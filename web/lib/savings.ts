// What the wallet says about pots. Pure functions over what the API answers.
import type { Pot, PotMove } from "@/graphql/savings";
import { dayInWords } from "./bank";
import { formatMoney, type Money } from "./money";

const ZERO = BigInt(0);
const DAY = 24 * 60 * 60 * 1000;

// How full a pot is, 0 to 100. A pot without a goal has nothing to be measured against.
export function filled({ balance, goal }: Pick<Pot, "balance" | "goal">): number | null {
  if (!goal) return null;
  const share = Number((BigInt(balance.amountMinor) * BigInt(1000)) / BigInt(goal.amountMinor)) / 10;
  return Math.min(100, Math.max(0, share));
}

export function toGo({ balance, goal }: Pick<Pot, "balance" | "goal">): Money | null {
  if (!goal) return null;
  const left = BigInt(goal.amountMinor) - BigInt(balance.amountMinor);
  return { ...goal, amountMinor: (left > ZERO ? left : ZERO).toString() };
}

// Whole weeks until a calendar day, counted from today where the reader is; under one week is 0.
function weeksUntil(day: string, now: Date): number {
  const [year, month, date] = day.split("-").map(Number);
  const today = Date.UTC(now.getFullYear(), now.getMonth(), now.getDate());
  return Math.floor((Date.UTC(year, month - 1, date) - today) / DAY / 7);
}

// What to put in each week to have the goal in time, to the cent above. Null when there is no goal, no date, nothing
// left to save or less than two weeks to spread it over.
export function weekly(pot: Pick<Pot, "balance" | "goal" | "targetOn">, now: Date): Money | null {
  const left = toGo(pot);
  if (!left || !pot.targetOn || left.amountMinor === "0") return null;
  const weeks = weeksUntil(pot.targetOn, now);
  if (weeks < 2) return null;
  const each = (BigInt(left.amountMinor) + BigInt(weeks - 1)) / BigInt(weeks);
  return { ...left, amountMinor: each.toString() };
}

// One plain sentence about where a pot stands.
export function standing(pot: Pick<Pot, "balance" | "goal" | "targetOn">, now: Date): string {
  const left = toGo(pot);
  if (!left) return pot.balance.amountMinor === "0" ? "Empty for now" : "No goal set";
  if (left.amountMinor === "0") return "Goal reached";
  const togo = `${formatMoney(left)} to go`;
  if (!pot.targetOn) return togo;
  const late = weeksUntil(pot.targetOn, now) < 0;
  const each = weekly(pot, now);
  if (each) return `${formatMoney(each)} a week gets you there by ${dayInWords(pot.targetOn, now)}`;
  return late ? `${togo}. You aimed for ${dayInWords(pot.targetOn, now)}` : `${togo} by ${dayInWords(pot.targetOn, now)}`;
}

export function moveTitle({ kind, amount, purchases }: Pick<PotMove, "kind" | "amount" | "purchases">): string {
  if (kind === "ROUND_UP") return purchases ? `Round-ups from ${purchases} ${purchases === 1 ? "purchase" : "purchases"}` : "Round-ups";
  if (kind === "SCHEDULED") return "Planned deposit";
  if (kind === "CLOSING") return "Pot closed";
  return amount.amountMinor.startsWith("-") ? "Taken out" : "Put in";
}
