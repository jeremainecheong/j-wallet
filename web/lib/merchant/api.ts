// Server-side client for the merchant REST API (edge_api /v1), as the
// signed-in team member and for the business they have open. The session
// stays on this server; the browser never sees it.
import "server-only";
import { edgeRequest } from "@/lib/edge";
import type { TaxAmount } from "@/lib/tax";
import { sessionToken } from "@/lib/team/session";
import { currentTeam, visitorHeaders } from "@/lib/team/api";

export { ApiError as MerchantApiError } from "@/lib/edge";

export type OrderLine = {
  kind: "sale" | "tip" | "shipping" | "gift_card" | "amount";
  name: string;
  detail: string | null;
  quantity: number;
  amount: number;
  tax: number;
};

export type Order = {
  id: string;
  object: "order";
  amount: number | string;
  currency: string;
  intent: "capture" | "authorize";
  status: "created" | "approved" | "completed" | "voided";
  merchant_reference: string;
  created: number | null;
  payment: string | null;
  // What went back to the buyer. The status stays completed.
  amount_refunded: number | string;
  refunded: boolean;
  checkout_url?: string;
  return_url?: string | null;
  /** The code the buyer used, already taken off the amount. */
  discount?: { code: string; amount: number } | null;
  /** The part a reward from the shop covered. Only on one order read by itself. */
  reward?: number;
  /** What was sold, when it is known, and the tax inside the amount. Only on one order read by itself. */
  lines?: OrderLine[];
  amount_tax?: number;
  taxes?: TaxAmount[];
  // The payment link it was made from.
  payment_link?: string | null;
  invoice?: string | null;
};

export type PaymentLink = {
  id: string;
  url: string;
  active: boolean;
  title: string;
  description: string;
  pricing: "fixed" | "open";
  amount: number | null;
  minimum: number | null;
  suggested: number | null;
  currency: string;
  quantity: number | null;
  remaining: number | null;
  sales: number;
  amount_collected: number | string;
  return_url: string | null;
  created: number | null;
};

export type CardPayment = {
  id: string;
  order: string;
  amount: number | string;
  currency: string;
  status: string;
  capture_method: string;
  payment_intent: string | null;
  failure_code: string | null;
  failure_message: string | null;
};

export type Refund = {
  id: string;
  order: string;
  payment: string;
  amount: number | string;
  currency: string;
  status: "pending" | "succeeded" | "failed" | string;
  reason: string | null;
  failure_reason: string | null;
};

export type WebhookEndpoint = {
  id: string;
  url: string;
  enabled_events: string[];
  status: string;
  livemode: boolean;
  created: number | null;
  secret?: string;
};

export type WebhookDelivery = {
  event: string;
  webhook_endpoint: string;
  event_type: string;
  status: string;
  attempts: number;
  last_response_status: number | null;
  last_error: string | null;
  next_attempt: number | null;
  delivered: number | null;
  created: number | null;
  // Invented, because the shop asked for a test.
  test_event: boolean;
};

export type WebhookAttempt = {
  number: number;
  trigger: "automatic" | "resend";
  succeeded: boolean;
  response_status: number | null;
  response_body: string | null;
  error: string | null;
  started: number;
  duration_ms: number;
};

export type WebhookDeliveryDetail = WebhookDelivery & { body: string; attempt_log: WebhookAttempt[] };

export type List<T> = { object: "list"; data: T[]; has_more: boolean };

type RequestOptions = { method?: "GET" | "POST"; body?: Record<string, unknown>; idempotencyKey?: string };

export async function merchantApi<T>(path: string, options: RequestOptions = {}): Promise<T> {
  const { merchantId } = await currentTeam();
  return edgeRequest<T>(path, {
    ...options,
    headers: { authorization: `Bearer ${await sessionToken()}`, "jwallet-merchant": merchantId, ...(await visitorHeaders()) },
  });
}

export type Balance = {
  object: "balance";
  currency: string;
  pending: number | string;
  available: number | string;
  held: number | string;
  reserved: number | string;
  total: number | string;
};

export type Payout = {
  id: string;
  amount: number | string;
  currency: string;
  status: "pending" | "in_transit" | "paid" | "failed" | "released" | string;
  component_count: number;
  destination: string | null;
  failure_code: string | null;
  created: number | null;
  method: "standard" | "instant";
  requested_method: "standard" | "instant";
  automatic: boolean;
  fee: number;
  waived_fee: number;
  bank_name: string | null;
  bank_last4: string | null;
  sent_at: number | null;
  arrival_date: number | null;
  paid_at: number | null;
  failed_at: number | null;
  released_at: number | null;
};

// Signed, so the nine amounts add up to the payout.
export type PayoutSummary = Record<"payments" | "fees" | "refunds" | "rewards" | "prepaid" | "disputes" | "held" | "carried_over" | "kept" | "other", number | string> & {
  payment_count: number;
  transaction_count: number;
};
export type PayoutDetail = Payout & { summary: PayoutSummary; reconciled: boolean };

export type PayoutTransaction = {
  id: string;
  type: string;
  amount: number | string;
  fee: number | string;
  net: number | string;
  currency: string;
  order: string | null;
  merchant_reference: string;
  source: string | null;
  created: number;
};

export type Dispute = {
  id: string;
  payment: string | null;
  amount: number | string;
  currency: string;
  reason: string;
  status: string;
  disposition: string | null;
  evidence: Record<string, string>;
  evidence_details: { due_by: number | null; submitted_at: number | null; has_evidence: boolean };
  funds_movements: { kind: string; amount: number | string }[];
  created: number | null;
  closed_at: number | null;
};

export type Account = {
  id: string;
  livemode: boolean;
  onboarding_status: string;
  charges_enabled: boolean;
  payouts_enabled: boolean;
  requirements: { currently_due: string[]; current_deadline: number | null; disabled_reasons: string[] };
  restrictions: { product: string; reason: string }[];
};

export type Hold = {
  id: string;
  kind: string;
  amount: number | string;
  currency: string;
  reason: string;
  status: string;
  source_type: string | null;
  source: string | null;
  release_after: number | null;
};
