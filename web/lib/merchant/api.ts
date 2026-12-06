// Server-side client for the merchant REST API (edge_api /v1). The secret key
// lives in an httpOnly cookie and is only read on the server; the browser
// never sees it.
import "server-only";
import { cookies } from "next/headers";

export const KEY_COOKIE = "jw_merchant_key";
const edgeApiUrl = () => process.env.EDGE_API_URL ?? "http://localhost:3001";

export class MerchantApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly code: string,
  ) {
    super(message);
    this.name = "MerchantApiError";
  }
}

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
};

export type List<T> = { object: "list"; data: T[]; has_more: boolean };

export async function merchantKey(): Promise<string | null> {
  return (await cookies()).get(KEY_COOKIE)?.value ?? null;
}

type RequestOptions = { method?: "GET" | "POST"; body?: Record<string, unknown>; idempotencyKey?: string; key?: string };

export async function merchantApi<T>(path: string, { method = "GET", body, idempotencyKey, key }: RequestOptions = {}): Promise<T> {
  const secret = key ?? (await merchantKey());
  if (!secret) throw new MerchantApiError("Sign in with your secret key.", 401, "api_key_missing");
  let response: Response;
  try {
    response = await fetch(`${edgeApiUrl()}${path}`, {
      method,
      headers: {
        authorization: `Bearer ${secret}`,
        accept: "application/json",
        ...(body ? { "content-type": "application/json" } : {}),
        ...(idempotencyKey ? { "idempotency-key": idempotencyKey } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
      cache: "no-store",
      signal: AbortSignal.timeout(10_000),
    });
  } catch {
    throw new MerchantApiError("J-Wallet did not answer. It may or may not have taken effect; try again.", 503, "unreachable");
  }
  const payload = (await response.json().catch(() => null)) as { error?: { message?: string; code?: string } } | null;
  if (!response.ok) {
    throw new MerchantApiError(
      payload?.error?.message ?? `J-Wallet answered HTTP ${response.status}.`,
      response.status,
      payload?.error?.code ?? "http_error",
    );
  }
  return payload as T;
}
