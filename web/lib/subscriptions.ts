// What a subscription says about itself. One wording, shared by the join page, the wallet and the shop's pages.
import type { Offer, Plan, Subscription, SubscriptionSwitch } from "@/graphql/subscriptions";
import { leftText, type Includes } from "./includes";
import { formatMoney } from "./money";

export type Period = { unit: "WEEK" | "MONTH" | "YEAR"; count: number };

export function everyText({ unit, count }: Period): string {
  const word = unit.toLowerCase();
  return count === 1 ? `a ${word}` : `every ${count} ${word}s`;
}

export const planPrice = (plan: Pick<Plan, "price" | "periodUnit" | "periodCount">) =>
  `${formatMoney(plan.price)} ${everyText({ unit: plan.periodUnit, count: plan.periodCount })}`;

export const periodOf = (plan: Pick<Plan, "periodUnit" | "periodCount">): Period => ({ unit: plan.periodUnit, count: plan.periodCount });

export function includesOf({ includes, includesCount, includesEvery }: Plan): Includes | null {
  return includes ? { name: includes, count: includesCount, every: includesEvery === "DAY" ? "day" : "period" } : null;
}

// When there is more of what the plan includes.
export function moreText(sub: Subscription, now: Date): string {
  if (!sub.moreAt) return "That was the last one.";
  if (sub.plan.includesEvery === "DAY") return "There is more tomorrow.";
  return `There is more from ${dayText(sub.moreAt, now)}.`;
}

export const freeDays = (days: number) => (days === 1 ? "1 day free" : `${days} days free`);

// "January 12", with the year when it is not this one.
export function dayText(iso: string, now: Date, timeZone?: string): string {
  const day = new Date(iso);
  const year = (at: Date) => at.toLocaleDateString("en-US", { year: "numeric", timeZone });
  return day.toLocaleDateString("en-US", { month: "long", day: "numeric", timeZone, ...(year(day) === year(now) ? {} : { year: "numeric" }) });
}

// Everything somebody agrees to, before the button.
export function offerText(offer: Offer, now: Date): string {
  const then = planPrice(offer.plan);
  if (offer.trial) return `Free until ${dayText(offer.firstChargeAt, now)}. Then ${then}, until you end it.`;
  return `${formatMoney(offer.dueToday)} today. Then ${then} from ${dayText(offer.nextChargeAt, now)}, until you end it.`;
}

export type When = "NOW" | "PERIOD_END";

// Everything a switch means, before the button.
export function switchText(sub: Subscription, { plan, now: today, laterAt }: SubscriptionSwitch, when: When, now: Date): string {
  const price = planPrice(plan);
  if (when === "NOW" && today) {
    const next = dayText(today.nextChargeAt, now);
    if (today.dueToday.amountMinor === "0") return `Nothing to pay today. ${plan.name} is free until ${next}. Then ${price}, until you end it.`;
    return `Starts today and is paid until ${next}. Then ${price}, until you end it.`;
  }
  const later = dayText(laterAt, now);
  const kept = `You keep ${sub.plan.name} until ${later}${sub.status === "ACTIVE" ? ", which is paid for" : ""}`;
  return `Nothing to pay today. ${kept}. Then ${plan.name} begins, at ${price}. You can change your mind until then.`;
}

const WHY: Record<string, string> = {
  insufficient_funds: "There was not enough money.",
  expired_card: "The card has expired.",
  card_removed: "The card is no longer in your wallet.",
  authentication_required: "Your bank wants you to confirm it yourself.",
  shop_unavailable: "The shop cannot take payments at the moment.",
};
export const whyRefused = (code: string | null) => WHY[code ?? ""] ?? "The card was declined.";

// Its next try has come, and is made within a minute.
export const tryingNow = (sub: Subscription, now: Date) => sub.status === "PAST_DUE" && sub.nextTryAt !== null && new Date(sub.nextTryAt) <= now;

// Where it stands, in a sentence or two.
export function standing(sub: Subscription, now: Date): string {
  const price = planPrice(sub.plan);
  const until = dayText(sub.periodEnd, now);
  const again = sub.resumesAt ? ` It starts again on ${dayText(sub.resumesAt, now)}.` : "";
  switch (sub.status) {
    case "JOINING":
      return "Your first payment is going through.";
    case "TRIALING":
    case "ACTIVE": {
      const free = sub.status === "TRIALING";
      if (sub.ends) return `Yours until ${until}. Nothing more is charged.`;
      if (sub.nextPlan && !sub.pauses) return `${sub.plan.name} until ${until}. Then ${sub.nextPlan.name} begins, at ${planPrice(sub.nextPlan)}.`;
      if (sub.pauses) return `${free ? "Free" : "Paid"} until ${until}, then it pauses.${again}`;
      return free ? `Free until ${until}. Then ${price}.` : `Renews on ${until} for ${formatMoney(sub.plan.price)}.`;
    }
    case "PAST_DUE":
      return [
        `The last payment did not go through. ${whyRefused(sub.failureCode)}`,
        sub.nextTryAt && (tryingNow(sub, now) ? "We are trying again now." : `We try again on ${dayText(sub.nextTryAt, now)}.`),
        sub.retryUntil && !sub.nextTryAt && `It ends on ${dayText(sub.retryUntil, now)} if it stays unpaid.`,
      ]
        .filter(Boolean)
        .join(" ");
    case "PAUSED":
      return `${sub.stoppedBy === "SHOP" ? "The shop paused this." : "Paused."} Nothing is charged.${again}`;
    case "CANCELED": {
      const on = dayText(sub.canceledAt ?? sub.periodEnd, now);
      if (sub.cancelReason === "payment_failed" || sub.cancelReason === "first_payment_failed") return `Ended on ${on}, because the payment did not go through. You owe nothing.`;
      if (sub.stoppedBy === "SHOP") return `The shop ended this on ${on}. Nothing more is charged.`;
      return `Ended on ${on}. Nothing more is charged.`;
    }
  }
}

export type Mark = { status: string; label: string };

// The badge. Its colour comes from StatusBadge.
export function mark(sub: Pick<Subscription, "status" | "ends" | "pauses" | "nextPlan">): Mark {
  if (sub.status === "ACTIVE" || sub.status === "TRIALING") {
    if (sub.ends) return { status: "canceled", label: "Ending" };
    if (sub.pauses) return { status: "accepted", label: "Pausing" };
    if (sub.nextPlan) return { status: "accepted", label: "Switching" };
    return sub.status === "TRIALING" ? { status: "approved", label: "Free trial" } : { status: "succeeded", label: "Active" };
  }
  return {
    JOINING: { status: "pending", label: "Starting" },
    PAST_DUE: { status: "pending", label: "Payment due" },
    PAUSED: { status: "accepted", label: "Paused" },
    CANCELED: { status: "canceled", label: "Ended" },
  }[sub.status];
}

// The short line under its name in a list.
export function nextText(sub: Subscription, now: Date): string {
  const until = dayText(sub.periodEnd, now);
  if (sub.status === "PAST_DUE") return "The payment did not go through";
  if (sub.status === "PAUSED") return sub.resumesAt ? `Starts again ${dayText(sub.resumesAt, now)}` : "Paused";
  if (sub.status === "JOINING") return "Starting";
  if (sub.status === "CANCELED") return `Ended ${dayText(sub.canceledAt ?? sub.periodEnd, now)}`;
  if (sub.ends) return `Ends ${until}`;
  const includes = includesOf(sub.plan);
  if (includes && sub.usesLeft > 0) return leftText(sub.usesLeft, includes, periodOf(sub.plan));
  if (sub.pauses) return `Pauses ${until}`;
  if (sub.nextPlan) return `Switches ${until}`;
  return `${sub.status === "TRIALING" ? "Free until" : "Renews"} ${until}`;
}
