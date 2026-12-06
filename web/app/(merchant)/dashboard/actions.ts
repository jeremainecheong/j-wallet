"use server";

import { cookies, headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import {
  KEY_COOKIE,
  MerchantApiError,
  merchantApi,
  type CardPayment,
  type Dispute,
  type List,
  type Order,
  type Refund,
  type WebhookEndpoint,
} from "@/lib/merchant/api";
import { EVIDENCE_FIELDS } from "@/lib/merchant/evidence";
import { parseMoney } from "@/lib/money";

export type ActionResult<T = object> = ({ ok: true } & T) | { ok: false; error: string; retry?: boolean } | null;

function failure(error: unknown): { ok: false; error: string; retry?: boolean } {
  if (error instanceof MerchantApiError) {
    // 5xx and 409 contention: unknown outcome, the same key is safe to retry.
    const retry = error.status >= 500 || error.code === "contention";
    return { ok: false, error: error.message, retry };
  }
  console.error(error);
  return { ok: false, error: "Something went wrong." };
}

const text = (form: FormData, name: string) => String(form.get(name) ?? "").trim();

export async function signIn(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const key = text(form, "key");
  if (!/^sk_(test|live)_\S{8,}$/.test(key)) return { ok: false, error: "Paste a secret key that starts with sk_test_." };
  if (key.startsWith("sk_live_")) return { ok: false, error: "This dashboard is sandbox only. Use an sk_test_ key." };
  try {
    await merchantApi<List<Order>>("/v1/orders?limit=1", { key });
  } catch (error) {
    if (error instanceof MerchantApiError && error.status === 401) return { ok: false, error: "J-Wallet did not accept that key." };
    return failure(error);
  }
  (await cookies()).set(KEY_COOKIE, key, {
    httpOnly: true,
    sameSite: "strict",
    secure: process.env.NODE_ENV === "production" && process.env.MERCHANT_COOKIE_INSECURE !== "1",
    path: "/",
    maxAge: 60 * 60 * 12,
  });
  redirect("/dashboard");
}

export async function signOut(): Promise<void> {
  (await cookies()).delete(KEY_COOKIE);
  redirect("/dashboard");
}

export async function createOrder(_prev: ActionResult<{ order: Order }>, form: FormData): Promise<ActionResult<{ order: Order }>> {
  const currency = text(form, "currency").toUpperCase() || "USD";
  const amount = parseMoney(text(form, "amount"), currency);
  if (!amount) return { ok: false, error: "Enter an amount more than zero, like 25 or 25.50." };
  const intent = text(form, "intent") === "authorize" ? "authorize" : "capture";
  const reference = text(form, "reference").slice(0, 200);
  try {
    const order = await merchantApi<Order>("/v1/orders", {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: { amount: amount.amountMinor, currency, intent, merchant_reference: reference },
    });
    revalidatePath("/dashboard");
    return { ok: true, order };
  } catch (error) {
    return failure(error);
  }
}

export async function changeOrder(
  _prev: ActionResult<{ payment: CardPayment }>,
  form: FormData,
): Promise<ActionResult<{ payment: CardPayment }>> {
  const id = text(form, "orderId");
  const action = text(form, "action");
  if (action !== "capture" && action !== "void") return { ok: false, error: "Unknown action." };
  try {
    const payment = await merchantApi<CardPayment>(`/v1/orders/${encodeURIComponent(id)}/${action}`, {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
    });
    revalidatePath(`/dashboard/orders/${id}`);
    revalidatePath("/dashboard");
    return { ok: true, payment };
  } catch (error) {
    return failure(error);
  }
}

export async function refundOrder(_prev: ActionResult<{ refund: Refund }>, form: FormData): Promise<ActionResult<{ refund: Refund }>> {
  const id = text(form, "orderId");
  const currency = text(form, "currency").toUpperCase();
  const raw = text(form, "amount");
  const amount = raw ? parseMoney(raw, currency) : null;
  if (raw && !amount) return { ok: false, error: "Enter an amount more than zero, or leave it blank to refund everything left." };
  try {
    const refund = await merchantApi<Refund>(`/v1/orders/${encodeURIComponent(id)}/refunds`, {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: { ...(amount ? { amount: amount.amountMinor } : {}), reason: text(form, "reason") || "requested_by_customer" },
    });
    revalidatePath(`/dashboard/orders/${id}`);
    return { ok: true, refund };
  } catch (error) {
    return failure(error);
  }
}

export async function createWebhook(
  _prev: ActionResult<{ endpoint: WebhookEndpoint }>,
  form: FormData,
): Promise<ActionResult<{ endpoint: WebhookEndpoint }>> {
  const url = text(form, "url");
  try {
    const parsed = new URL(url);
    if (parsed.protocol !== "https:" && parsed.protocol !== "http:") throw new Error();
  } catch {
    return { ok: false, error: "Enter a full URL, like https://example.com/webhooks." };
  }
  const events = form.getAll("events").map(String).filter(Boolean);
  try {
    const endpoint = await merchantApi<WebhookEndpoint>("/v1/webhook_endpoints", {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: { url, enabled_events: events.length ? events : ["*"] },
    });
    revalidatePath("/dashboard/webhooks");
    return { ok: true, endpoint };
  } catch (error) {
    return failure(error);
  }
}

export async function disableWebhook(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await merchantApi(`/v1/webhook_endpoints/${encodeURIComponent(text(form, "endpointId"))}/disable`, { method: "POST" });
    revalidatePath("/dashboard/webhooks");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function resendWebhook(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await merchantApi(`/v1/webhook_endpoints/${encodeURIComponent(text(form, "endpointId"))}/resend`, {
      method: "POST",
      body: { event_id: text(form, "eventId") },
    });
    revalidatePath("/dashboard/webhooks");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}


export async function saveDisputeEvidence(
  _prev: ActionResult<{ dispute: Dispute; submitted: boolean }>,
  form: FormData,
): Promise<ActionResult<{ dispute: Dispute; submitted: boolean }>> {
  const id = text(form, "disputeId");
  const submit = text(form, "intent") === "submit";
  const evidence: Record<string, string> = {};
  for (const field of EVIDENCE_FIELDS) {
    const value = text(form, `evidence.${field}`);
    if (value) evidence[field] = value.slice(0, 20_000);
  }
  if (submit && Object.keys(evidence).length === 0) {
    return { ok: false, error: "Add at least one piece of evidence before submitting." };
  }
  try {
    const dispute = await merchantApi<Dispute>(`/v1/disputes/${encodeURIComponent(id)}`, {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: { evidence, ...(submit ? { submit: true } : {}) },
    });
    revalidatePath(`/dashboard/disputes/${id}`);
    revalidatePath("/dashboard/disputes");
    return { ok: true, dispute, submitted: submit };
  } catch (error) {
    return failure(error);
  }
}

export async function acceptDispute(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const id = text(form, "disputeId");
  try {
    await merchantApi(`/v1/disputes/${encodeURIComponent(id)}/close`, {
      method: "POST",
      body: { reason: text(form, "reason") || "merchant_accepted" },
    });
    revalidatePath(`/dashboard/disputes/${id}`);
    revalidatePath("/dashboard/disputes");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function startOnboarding(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const submitted = text(form, "submitted") === "1";
  const legalName = text(form, "legalName");
  const email = text(form, "supportEmail");
  if (!submitted && (!legalName || !/^\S+@\S+\.\S+$/.test(email))) {
    return { ok: false, error: "Enter your business's legal name and a support email." };
  }
  const head = await headers();
  const host = head.get("x-forwarded-host") ?? head.get("host");
  const proto = head.get("x-forwarded-proto") ?? "http";
  let url: string;
  try {
    const link = await merchantApi<{ url: string }>("/v1/account/onboarding_link", {
      method: "POST",
      body: {
        ...(submitted ? {} : { legal_name: legalName, support_email: email }),
        ...(host ? { return_url: `${proto}://${host}/dashboard` } : {}),
      },
    });
    url = link.url;
  } catch (error) {
    return failure(error);
  }
  if (!/^https?:\/\//.test(url)) return { ok: false, error: "J-Wallet returned an onboarding link this page cannot open." };
  redirect(url);
}
