// A shop's subscriptions as the API returns them. Amounts are integer minor units.
import type { Amount } from "@/lib/billing/types";
import { includesText, leftText, type Includes } from "@/lib/includes";
import { everyText, type Mark, type Period } from "@/lib/subscriptions";
import { plural, restMoney } from "./format";

type Terms = { amount: number; currency: string; period_unit: "week" | "month" | "year"; period_count: number };
type HeadCount = { active: number; trialing: number; past_due: number; paused: number };

export type Plan = Terms & {
  id: string;
  url: string;
  /** closed: nobody new; ended: over for everyone on it too. */
  status: "active" | "closed" | "ended";
  name: string;
  description: string;
  trial_days: number;
  /** What people get to use at the counter; null for nothing. */
  includes: Includes | null;
  /** Offered to members of the shop's other plans. */
  switchable: boolean;
  subscribers: HeadCount;
  created: number;
};

export type Subscriber = Terms & {
  id: string;
  plan: string;
  plan_name: string;
  /** Begins at current_period_end. */
  next_plan: string | null;
  next_plan_name: string | null;
  customer: string;
  /** null for a role that may not see who customers are. */
  customer_email: string | null;
  status: "trialing" | "active" | "past_due" | "paused" | "canceled";
  pay_with: "balance" | "card";
  current_period_start: number;
  current_period_end: number;
  cancel_at_period_end: boolean;
  pause_at_period_end: boolean;
  resumes_at: number | null;
  stopped_by: "customer" | "shop" | "jwallet" | null;
  canceled_at: number | null;
  cancel_reason: string | null;
  failure_code: string | null;
  next_try_at: number | null;
  includes: (Includes & { left: number; more_at: number | null }) | null;
  created: number;
};

/** One of what a plan includes, handed over. */
export type PassUse = {
  id: string;
  subscription: string;
  plan_name: string;
  name: string;
  /** The customer's phone shows it too. */
  number: string;
  customer_email: string | null;
  used_by: "customer" | "shop";
  used_at: number;
  undone_at: number | null;
};

/** offered: whether any plan includes something. */
export type PassesToday = { offered: boolean; uses: PassUse[] };

export type SubscriberPayment = {
  id: string;
  order: string;
  /** null on old payments. */
  plan_name: string | null;
  amount: number;
  /** Taken off for what was not used of the plan before. */
  credit: number;
  currency: string;
  status: "open" | "paid" | "failed";
  period_start: number;
  period_end: number;
  tries: number;
  failure_code: string | null;
  paid_at: number | null;
};

export type Results = {
  /** What everybody who pays now brings in, spread over months. */
  monthly: Amount;
  people: HeadCount;
  last_30_days: { joined: number; left: number; taken: Amount; recovered: Amount; used: number };
  /** The last 12, oldest first. */
  weeks: { starts_on: string; taken_minor: number; payments: number }[];
};

const periodOf = (terms: Terms): Period => ({ unit: terms.period_unit.toUpperCase() as Period["unit"], count: terms.period_count });
export const termsText = (terms: Terms) => `${restMoney(terms.amount, terms.currency)} ${everyText(periodOf(terms))}`;
export const planIncludes = (plan: Plan) => plan.includes && includesText(plan.includes, periodOf(plan));
export const stillLeft = (sub: Subscriber) => sub.includes && leftText(sub.includes.left, sub.includes, periodOf(sub));

// What renews next year says so.
export const dayStyle = ({ period_unit }: Terms) => (period_unit === "year" ? "with year" : true);

export const PLAN_STATE: Record<Plan["status"], Mark> = {
  active: { status: "selling", label: "Open" },
  closed: { status: "off", label: "Closed to new people" },
  ended: { status: "off", label: "Ended" },
};

export const people = (count: number) => plural(count, "person", "people");

// Everybody who has it, paying right now or not.
export const headCount = ({ active, trialing, past_due, paused }: HeadCount) => active + trialing + past_due + paused;

// "12 paying, 3 on a free trial, 1 overdue": only what there is.
export function countsText({ active, trialing, past_due, paused }: HeadCount): string {
  const parts = [
    [active, "paying"],
    [trialing, "on a free trial"],
    [past_due, "overdue"],
    [paused, "paused"],
  ] as const;
  return parts.filter(([count]) => count > 0).map(([count, what]) => `${count.toLocaleString("en-US")} ${what}`).join(", ") || "Nobody yet";
}

export function subscriberMark(sub: Subscriber): Mark {
  if (sub.status === "active" || sub.status === "trialing") {
    if (sub.cancel_at_period_end) return { status: "canceled", label: "Leaving" };
    if (sub.pause_at_period_end) return { status: "accepted", label: "Pausing" };
    return sub.status === "active" ? { status: "succeeded", label: "Paying" } : { status: "approved", label: "Free trial" };
  }
  return { past_due: { status: "pending", label: "Overdue" }, paused: { status: "accepted", label: "Paused" }, canceled: { status: "canceled", label: "Left" } }[sub.status];
}

// The next thing to happen: a label and its moment.
export function nextStep(sub: Subscriber): { label: string; at: number | null } {
  switch (sub.status) {
    case "past_due":
      return sub.next_try_at ? { label: "Next try", at: sub.next_try_at } : { label: "Waits for the customer", at: null };
    case "paused":
      return sub.resumes_at ? { label: "Starts again", at: sub.resumes_at } : { label: "Until they return", at: null };
    case "canceled":
      return { label: "Left", at: sub.canceled_at };
    default:
      if (sub.cancel_at_period_end) return { label: "Ends", at: sub.current_period_end };
      if (sub.pause_at_period_end) return { label: "Pauses", at: sub.current_period_end };
      if (sub.next_plan_name) return { label: `Switches to ${sub.next_plan_name}`, at: sub.current_period_end };
      return { label: sub.status === "trialing" ? "First payment" : "Renews", at: sub.current_period_end };
  }
}

const REFUSED: Record<string, string> = {
  insufficient_funds: "Not enough money",
  expired_card: "The card has expired",
  card_removed: "They removed the card",
  authentication_required: "Their bank wants them to confirm it",
};
export const refusedText = (code: string | null) => REFUSED[code ?? ""] ?? "The card was declined";

export const who = (sub: Subscriber) => sub.customer_email ?? "A customer";

export function whyLeft(sub: Subscriber): string {
  if (sub.cancel_reason === "payment_failed") return "The payment kept failing, so it ended by itself.";
  if (sub.cancel_reason === "disputed") return "They disputed a payment, so it ended by itself.";
  if (sub.cancel_reason === "shop_unavailable") return "You could not take payments for two weeks, so it ended by itself.";
  return sub.stopped_by === "shop" ? "You ended it." : "They ended it.";
}
