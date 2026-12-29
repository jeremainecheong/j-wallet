// What the gift card pages share.
import type { GiftCard } from "@/graphql/giftCards";
import { formatMoney, parseMoney, type Money } from "./money";
import { isZero, plainMoney } from "./rewards";

// What the page offers with one tap, in minor units.
const USUAL = [2_500, 5_000, 10_000];

export const usualAmounts = ({ least, most }: { least: Money; most: Money }): Money[] =>
  USUAL.filter((minor) => minor >= Number(least.amountMinor) && minor <= Number(most.amountMinor)).map((minor) => ({ ...least, amountMinor: String(minor) }));

// The amount somebody typed, or what is wrong with it.
export function giftAmount(typed: string, { least, most }: { least: Money; most: Money }): { amount: Money } | { problem: string } {
  const amount = parseMoney(typed, least.currency);
  const minor = Number(amount?.amountMinor ?? 0);
  const fits = amount && minor >= Number(least.amountMinor) && minor <= Number(most.amountMinor);
  return fits ? { amount } : { problem: `Choose an amount from ${plainMoney(least)} to ${plainMoney(most)}.` };
}

// "abcd 2345 efgh 6789": easier to read out and to type.
export const inFours = (code: string) => code.match(/.{1,4}/g)?.join(" ") ?? code;

// What stands under the amount on a card that somebody opened.
export function giftNote({ state, yours, left, value, merchantName }: GiftCard): string {
  switch (state) {
    case "SAVED":
      return "This card is in someone’s wallet, so nobody else can use it.";
    case "CHECKING":
      return "The payment for it is being checked. It cannot be used until that is done.";
    case "CANCELLED":
      return "It was cancelled and cannot be used. Ask whoever gave it to you.";
    case "EMPTY":
      return "All of it has been spent.";
    case "READY":
      if (left && !isZero(left) && left.amountMinor !== value.amountMinor) return `Left of ${formatMoney(value)}, to spend at ${merchantName}`;
      return yours ? `To spend at ${merchantName}` : `To spend at ${merchantName}, all at once or bit by bit`;
  }
}
