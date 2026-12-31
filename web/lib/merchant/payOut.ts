// Paying a shop out: what it costs, what is in the way, and the words for both.
// Used by the page and by the forms on it, so it holds no server code.
export type Speed = "standard" | "instant";

export type Schedule = {
  frequency: "daily" | "weekly" | "monthly" | "manual";
  /** 1 is Monday. */
  weekday: number | null;
  /** 1 to 28, or 31 for the last day of the month. */
  day_of_month: number | null;
  next_run: string | null;
};

export type PayoutOptions = {
  currency: string;
  available: number;
  /** What may go now: available, less what the shop owes. */
  payable: number;
  owed: number;
  minimum: number;
  blocked: string | null;
  blocked_until: string | null;
  instant: { blocked: string | null; maximum: number; left_today: number; fee_bps: number; fee_minimum: number };
  bank: { name: string; last4: string; kind: string; instant: boolean } | null;
  schedule: Schedule;
};

/** Rounded the way core rounds it. The fee comes out of what leaves the balance. */
export const instantFee = (amount: number, { fee_bps, fee_minimum }: Pick<PayoutOptions["instant"], "fee_bps" | "fee_minimum">) =>
  Math.max(Math.floor((amount * fee_bps + 5_000) / 10_000), fee_minimum);

const BLOCKED: Record<string, string> = {
  not_eligible: "Payouts open once we have checked your business.",
  bank_changed: "Your bank details changed, so payouts are paused for a day to keep your money safe.",
  in_progress: "A payout is being sent now. You can send another when it is done.",
  nothing_to_pay: "There is nothing to pay out yet. Sales show up here once they clear.",
};
export const whyBlocked = (code: string | null) => (code ? (BLOCKED[code] ?? "Payouts are paused right now.") : null);

const INSTANT_BLOCKED: Record<string, string> = {
  bank_unknown: "Ready once we have your bank account.",
  bank_unsupported: "Your bank does not take instant payouts.",
  bank_new: "Opens once a standard payout has reached this bank account.",
  open_disputes: "Paused while several payments are disputed.",
  switched_off: "Not available right now. A standard payout is free.",
  daily_limit: "You have used today's instant payouts. They open again tomorrow.",
};
export const whyNotInstant = (code: string | null) => (code ? (INSTANT_BLOCKED[code] ?? whyBlocked(code)) : null);

/** What is wrong with an amount before it is sent, or null. */
export function amountProblem(amount: number | null, speed: Speed, options: PayoutOptions, money: (minor: number) => string): string | null {
  if (amount === null) return "Enter an amount, like 25 or 25.50.";
  if (amount < options.minimum) return `The smallest payout is ${money(options.minimum)}.`;
  if (amount > options.payable) return `You can pay out up to ${money(options.payable)}.`;
  if (speed === "instant" && amount > options.instant.maximum) return `Up to ${money(options.instant.maximum)} can go instantly right now.`;
  return null;
}

export const WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];

export function ordinal(n: number): string {
  const tail = n % 100 > 10 && n % 100 < 14 ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th");
  return `${n}${tail}`;
}

export function scheduleWords({ frequency, weekday, day_of_month }: Pick<Schedule, "frequency" | "weekday" | "day_of_month">): string {
  if (frequency === "manual") return "Only when you ask";
  if (frequency === "weekly") return `Every ${WEEKDAYS[(weekday ?? 1) - 1]}`;
  if (frequency === "monthly") return day_of_month === 31 ? "The last day of every month" : `The ${ordinal(day_of_month ?? 1)} of every month`;
  return "Every day";
}

/** "First Bank ending in 6789". */
export const bankWords = (bank: { name: string | null; last4: string | null } | null) =>
  bank?.last4 ? `${bank.name || "Your bank"} ending in ${bank.last4}` : "your bank";

type Progress = {
  status: string;
  method: Speed;
  requested_method: Speed;
  automatic: boolean;
  created: number | null;
  sent_at: number | null;
  arrival_date: number | null;
  paid_at: number | null;
  failed_at: number | null;
  released_at: number | null;
};
export type Step = { key: string; label: string; at: number | null; state: "done" | "now" | "next" | "problem"; expected?: boolean };

/** Where a payout has got to, first step first. */
export function payoutSteps(p: Progress): Step[] {
  const started: Step = { key: "made", label: p.automatic ? "Made by your schedule" : "You asked for it", at: p.created, state: "done" };
  const failed = p.status === "failed" || p.status === "released";
  const sent: Step = { key: "sent", label: "Sent to your bank", at: p.sent_at, state: p.sent_at ? "done" : "now" };
  if (failed) {
    return [
      started,
      ...(p.sent_at ? [sent] : []),
      ...(p.paid_at ? [{ key: "paid", label: "In your bank", at: p.paid_at, state: "done" } as Step] : []),
      { key: "failed", label: p.sent_at ? "Your bank sent it back" : "It could not be sent", at: p.failed_at, state: "problem" },
      { key: "back", label: "Back in your balance", at: p.released_at, state: p.status === "released" ? "done" : "now" },
    ];
  }
  const landed: Step = p.paid_at
    ? { key: "paid", label: "In your bank", at: p.paid_at, state: "done" }
    : { key: "paid", label: "In your bank", at: p.arrival_date, state: p.sent_at ? "now" : "next", expected: true };
  return [started, sent, landed];
}

/** Still moving fast enough to watch: about to be sent, or landing within minutes. */
export const worthWatching = (p: Pick<Progress, "status" | "method">) => p.status === "pending" || (p.status === "in_transit" && p.method === "instant");
