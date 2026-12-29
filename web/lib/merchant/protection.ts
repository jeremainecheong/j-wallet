// What a shop sees of the fraud checks on payments to it.
export type Strictness = "relaxed" | "standard" | "strict";

export type ProtectedPayment = {
  order_id: string;
  amount: number;
  currency: string;
  status: "stopped" | "checking" | "paid_out" | "refunded" | "closed";
  reasons: string[];
  created_at: number;
};

export type Protection = {
  strictness: Strictness;
  guest_limit: number | null;
  checked: number;
  stopped: number;
  stopped_amount: number;
  checking: number;
  checking_amount: number;
  currency: string;
  payments: ProtectedPayment[];
};

export const LEVELS: { value: Strictness; label: string; hint: string }[] = [
  { value: "relaxed", label: "Relaxed", hint: "Stops only what is almost certainly fraud. For a counter where you see who pays." },
  { value: "standard", label: "Standard", hint: "Right for most shops." },
  { value: "strict", label: "Strict", hint: "Looks twice sooner. For things that are easy to sell on, like gift cards or phones." },
];

export const PAYMENT_STATUS: Record<ProtectedPayment["status"], { label: string; tone: string }> = {
  stopped: { label: "Stopped", tone: "declined" },
  checking: { label: "Being checked", tone: "under_review" },
  paid_out: { label: "Checked, yours", tone: "succeeded" },
  refunded: { label: "Refunded", tone: "refunded" },
  closed: { label: "Settled", tone: "ended" },
};

// The one line under the figure.
export function protectionLine({ checked, stopped }: Pick<Protection, "checked" | "stopped">): string {
  if (checked === 0) return "No payments to check yet. This starts with your first one.";
  const payments = `${checked.toLocaleString("en-US")} ${checked === 1 ? "payment" : "payments"} checked in 30 days`;
  if (stopped === 0) return `${payments}, and nothing had to be stopped.`;
  return `${payments}, ${stopped.toLocaleString("en-US")} of them stopped.`;
}
