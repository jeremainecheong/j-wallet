// Dividing a bill to the last cent. Amounts are minor units.
import type { MoneyAsk } from "@/graphql/requests";
import type { Money } from "./money";

const ZERO = BigInt(0);
const ONE = BigInt(1);
export const sum = (amounts: bigint[]) => amounts.reduce((total, amount) => total + amount, ZERO);

export type Split = { own: bigint; shares: bigint[] };

// Everyone else pays the same; whoever asks takes the odd cents. When the asker is not part of the bill, the first people
// pay one cent more.
export function splitEvenly(total: bigint, people: number, withMe: boolean): Split {
  if (people < 1) return { own: withMe ? total : ZERO, shares: [] };
  const heads = BigInt(people + (withMe ? 1 : 0));
  const each = total / heads;
  if (withMe) return { own: total - each * BigInt(people), shares: Array<bigint>(people).fill(each) };
  const odd = total % heads;
  return { own: ZERO, shares: Array.from({ length: people }, (_, i) => (BigInt(i) < odd ? each + ONE : each)) };
}

const EMAIL = /^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$/;

// Pulls addresses out of whatever was typed or pasted. rest is what is not (yet) an address.
export function takeEmails(text: string): { emails: string[]; rest: string } {
  const words = text.split(/[\s,;<>]+/).filter(Boolean);
  const emails = words.filter((word) => EMAIL.test(word)).map((word) => word.toLowerCase());
  return { emails: [...new Set(emails)], rest: words.filter((word) => !EMAIL.test(word)).join(" ") };
}

export type AskProgress = { asked: Money; paid: Money; owed: Money; people: number; paidPeople: number; waiting: number };

// How an ask is going. Shares that were declined, taken back or ran out are no longer part of it.
export function askProgress(ask: MoneyAsk): AskProgress {
  const paid = ask.shares.filter((share) => share.status === "PAID" || share.status === "SETTLED");
  const waiting = ask.shares.filter((share) => share.status === "OPEN");
  const money = (shares: MoneyAsk["shares"]): Money => ({
    amountMinor: sum(shares.map((share) => BigInt(share.amount.amountMinor))).toString(),
    currency: ask.total.currency,
  });
  const live = [...paid, ...waiting];
  return { asked: money(live), paid: money(paid), owed: money(waiting), people: live.length, paidPeople: paid.length, waiting: waiting.length };
}

export const askTitle = (ask: Pick<MoneyAsk, "note" | "merchantName">) => ask.note || ask.merchantName || "Money request";

// What to top up so the balance covers an amount: the gap in whole dollars, never less than five.
export function shortfall(available: Money, amount: Money): string {
  const gap = BigInt(amount.amountMinor) - BigInt(available.amountMinor);
  const whole = (gap + BigInt(99)) / BigInt(100);
  return (whole < BigInt(5) ? BigInt(5) : whole).toString();
}
