// What a shop's reward terms mean, in sums and in words. The sums are the ones core uses to pay out
// (ruby/core/packs/rewards/app/services/rewards/terms.rb); change both together.
import type { RewardOutcome, RewardProgram } from "@/graphql/rewards";
import { feeOn } from "@/lib/pricing";
import type { Rates } from "@/lib/billing/types";
import { formatMoney, type Money } from "./money";

const minor = (money: Money) => Number(money.amountMinor);
const like = (money: Money, amount: number): Money => ({ ...money, amountMinor: String(amount) });
export const isZero = (money: Money) => minor(money) === 0;
// $6, but $6.50.
export const plainMoney = (money: Money) => formatMoney(money).replace(/\.00$/, "");
export const percentText = (bps: number) => `${bps / 100}%`;

export function ordinal(n: number): string {
  const tail = n % 100 > 10 && n % 100 < 14 ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th");
  return `${n}${tail}`;
}

// The visits to pay for before the one that is on the shop.
export const stampsNeeded = (program: RewardProgram) => (program.every ?? 1) - 1;

// What the buyer still pays once the reward is taken off.
export const atMost = (reward: Money, amount: Money) => (minor(reward) > minor(amount) ? amount : reward);

export const afterReward = (amount: Money, reward: Money) => like(amount, Math.max(0, minor(amount) - minor(reward)));

// "Every 10th visit is on us, up to $6" / "5% back to spend here"
export function offerText(program: RewardProgram): string {
  if (program.kind === "CASHBACK") return `${percentText(program.percentBps ?? 0)} back to spend here`;
  return `Every ${ordinal(program.every ?? 0)} visit is on us, up to ${plainMoney(program.rewardAmount ?? program.minPurchase)}`;
}

export type Earning = { stamp: boolean; stamps: number; credit: Money };

// What paying this much from the balance would earn. Null when it earns nothing.
export function earning(program: RewardProgram | null, stamps: number, paid: Money): Earning | null {
  if (!program || program.minPurchase.currency !== paid.currency) return null;
  const amount = minor(paid);
  if (amount <= 0 || amount < minor(program.minPurchase)) return null;
  if (program.kind === "CASHBACK") {
    const back = Math.floor((amount * (program.percentBps ?? 0)) / 10_000);
    return back > 0 ? { stamp: false, stamps, credit: like(paid, back) } : null;
  }
  const full = stamps + 1 >= stampsNeeded(program);
  return { stamp: true, stamps: full ? stamps + 1 - stampsNeeded(program) : stamps + 1, credit: full && program.rewardAmount ? program.rewardAmount : like(paid, 0) };
}

// One line for the purchase in front of the buyer.
export function earningText(program: RewardProgram, stamps: number, paid: Money): string {
  const earned = earning(program, stamps, paid);
  if (!earned) {
    if (minor(paid) > 0 && minor(paid) < minor(program.minPurchase)) return `Purchases from ${plainMoney(program.minPurchase)} earn here.`;
    return "The part your reward covers earns nothing.";
  }
  if (!earned.stamp) return `You get ${formatMoney(earned.credit)} back to spend here.`;
  if (!isZero(earned.credit)) return `This fills your card. Your next visit is on us, up to ${plainMoney(earned.credit)}.`;
  return `This is stamp ${earned.stamps} of ${stampsNeeded(program)}.`;
}

// What the purchase did, once it has gone through.
export function outcomeText(program: RewardProgram | null, outcome: RewardOutcome): string | null {
  if (outcome.stampsEarned > 0 && !isZero(outcome.earned)) return `Your card is full. Your next visit is on us, up to ${plainMoney(outcome.credit)}.`;
  if (outcome.stampsEarned > 0 && program) {
    const left = stampsNeeded(program) - outcome.stamps;
    return `Stamp ${outcome.stamps} is yours. ${left} more and the next visit is on us.`;
  }
  if (!isZero(outcome.earned)) return `You got ${formatMoney(outcome.earned)} back. You have ${formatMoney(outcome.credit)} to spend here.`;
  if (!isZero(outcome.used)) return isZero(outcome.credit) ? "Your reward is used. A new one starts with your next visit." : `You have ${formatMoney(outcome.credit)} left to spend here.`;
  return null;
}

const SOON_DAYS = 45;

// "Use it by Mar 4", only when the end is near enough to matter.
export function endsText(expiresAt: string | null, now: Date): string | null {
  if (!expiresAt) return null;
  const at = new Date(expiresAt);
  if (at.getTime() - now.getTime() > SOON_DAYS * 86_400_000) return null;
  return `Ends ${at.toLocaleDateString("en-US", { month: "short", day: "numeric" })} without another visit`;
}

// ---- for the shop ----------------------------------------------------------------------------------------------------

// The most a stamp card's reward may be worth: what it takes to fill the card.
export const mostReward = (every: number, minPurchase: number) => minPurchase * (every - 1);

export type RoundCost = { visits: number; sales: number; given: number; saved: number };

// One round of a reward at a usual sale, all in minor units: what is sold, what is given, and what paying from a balance
// instead of by card saves in fees. For cash back a round is ten visits, so the figures are easy to picture.
export function roundCost(program: RewardProgram, sale: number, rates: Rates): RoundCost {
  const saving = (paid: number) => (paid > 0 ? Math.max(0, feeOn(paid, rates.card) - feeOn(paid, rates.wallet)) : 0);
  if (program.kind === "CASHBACK") {
    const back = Math.floor((sale * (program.percentBps ?? 0)) / 10_000);
    return { visits: 10, sales: sale * 10, given: back * 10, saved: saving(sale) * 10 };
  }
  const paying = stampsNeeded(program);
  const given = Math.min(program.rewardAmount ? minor(program.rewardAmount) : 0, sale);
  return { visits: paying + 1, sales: sale * (paying + 1), given, saved: saving(sale) * paying + saving(sale - given) };
}
