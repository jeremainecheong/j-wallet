// What the dashboard's billing API returns. Amounts are integer minor units.
export type Amount = { amount_minor: number; currency: string };
export type Rate = { bps: number; fixed: number };
export type Rates = { card: Rate; wallet: Rate };
export type LimitName = "api_keys" | "webhook_endpoints" | "team_members";

export type Plan = {
  id: string;
  name: string;
  description: string;
  price: Amount;
  /** null: every payment is included. */
  included_payments: number | null;
  overage_price: Amount;
  rates: Rates;
  /** A missing name is unlimited. */
  limits: Partial<Record<LimitName, number>>;
};

export type Usage = {
  from: string;
  to: string;
  payments: number;
  volume: Amount;
  fees: Amount;
  included_payments: number | null;
  overage_payments: number;
  overage_amount: Amount;
  /** Only days with payments. */
  days: { date: string; payments: number; volume_minor: number }[];
};

export type Billing = {
  id: string;
  plan: Plan;
  /** Takes over when the period ends. */
  pending_plan: Plan | null;
  status: "free" | "active" | "trialing" | "past_due";
  current_period_start: string | null;
  current_period_end: string | null;
  rates: Rates;
  custom_rates: boolean;
  card: { brand: string; last4: string; exp_month: number; exp_year: number } | null;
  has_portal: boolean;
  usage: Usage;
  limits: { name: LimitName; used: number | null; maximum: number | null }[];
  plans: Plan[];
};

export type Invoice = {
  id: string;
  number: string | null;
  status: "draft" | "open" | "paid" | "uncollectible" | "void";
  description: string;
  amount_due: Amount;
  amount_paid: Amount;
  url: string | null;
  pdf_url: string | null;
  issued_at: string | null;
  paid_at: string | null;
  next_attempt_at: string | null;
};
