// What the wallet says about spending and budgets. Pure functions over what the API answers.
import type { Budget, Spending, SpendingMonth } from "@/graphql/spending";
import { formatMoney, type Money } from "./money";

const minor = (money: Money) => BigInt(money.amountMinor);
const ZERO = BigInt(0);

const first = (month: string) => {
  const [year, number] = month.split("-").map(Number);
  return new Date(year, number - 1, 1);
};
export const monthName = (month: string) => first(month).toLocaleDateString("en-US", { month: "long" });
export const monthTitle = (month: string) => first(month).toLocaleDateString("en-US", { month: "long", year: "numeric" });
export const monthShort = (month: string) => first(month).toLocaleDateString("en-US", { month: "short" });

// Each month's height next to the busiest one, 0 to 100. Any spending at all shows.
export function heights(months: SpendingMonth[]): number[] {
  const most = months.reduce((max, { amount }) => (minor(amount) > max ? minor(amount) : max), BigInt(1));
  return months.map(({ amount }) => (minor(amount) === ZERO ? 0 : Math.max(6, Number((minor(amount) * BigInt(100)) / most))));
}

// How a month compares with the one before it. This month is not over, so it is only compared once it is ahead.
export function comparison(months: SpendingMonth[], index: number): string | null {
  const before = months[index - 1];
  const here = months[index];
  if (!before || minor(before.amount) === ZERO) return null;
  const more = minor(here.amount) - minor(before.amount);
  const name = monthName(before.month);
  if (more > ZERO) return `${formatMoney({ ...here.amount, amountMinor: more.toString() })} more than ${name}`;
  if (index === months.length - 1) return `${formatMoney(before.amount)} in all of ${name}`;
  return more === ZERO ? `The same as ${name}` : `${formatMoney({ ...here.amount, amountMinor: (-more).toString() })} less than ${name}`;
}

// How much of a budget is used, 0 to 100, and what is left of it (or how far past it is).
export function budgetState({ amount, spent }: Pick<Budget, "amount" | "spent">): { share: number; text: string; over: boolean } {
  const left = minor(amount) - minor(spent);
  const over = left < ZERO;
  const money = formatMoney({ ...amount, amountMinor: (over ? -left : left).toString() });
  return { share: Math.min(100, Number((minor(spent) * BigInt(100)) / minor(amount))), text: over ? `${money} over` : `${money} left`, over };
}

// Shops with a budget but nothing spent this month still belong on the page.
export function budgetFor({ budgets }: Spending, merchantId: string | null): Budget | undefined {
  return budgets.find((budget) => budget.merchantId === merchantId);
}
