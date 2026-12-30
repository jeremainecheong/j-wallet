"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import {
  merchantApi,
  type CardPayment,
  type Dispute,
  type Order,
  type PaymentLink,
  type Refund,
  type WebhookDelivery,
  type WebhookDeliveryDetail,
  type WebhookEndpoint,
} from "@/lib/merchant/api";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { SealedReceipt } from "@/lib/books/proof";
import { EVIDENCE_FIELDS } from "@/lib/merchant/evidence";
import { publicUrl } from "@/lib/merchant/paymentLinks";
import { parseMoney } from "@/lib/money";
import { siteOrigin } from "@/lib/origin";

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

// The proof that a sale is in the sealed record, null until it is sealed.
export async function orderReceipt(orderId: string): Promise<ActionResult<{ proof: SealedReceipt | null }>> {
  try {
    const { proof } = await merchantApi<{ proof: SealedReceipt | null }>(`/v1/orders/${encodeURIComponent(orderId)}/receipt`);
    return { ok: true, proof };
  } catch (error) {
    return failure(error);
  }
}

// The new link comes back with its public address, ready to share.
export async function createPaymentLink(
  _prev: ActionResult<{ link: PaymentLink; url: string }>,
  form: FormData,
): Promise<ActionResult<{ link: PaymentLink; url: string }>> {
  const currency = text(form, "currency").toUpperCase() || "USD";
  const title = text(form, "title");
  if (!title) return { ok: false, error: "Say what you are selling." };
  const open = text(form, "pricing") === "open";
  // Each field that holds money, and whether it must be filled in.
  const money: [string, boolean][] = open ? [["minimum", false], ["suggested", false]] : [["amount", true]];
  const amounts: Record<string, string> = {};
  for (const [name, required] of money) {
    const typed = text(form, name);
    const amount = parseMoney(typed, currency);
    if (!amount && (typed || required)) return { ok: false, error: "Enter an amount more than zero, like 25 or 25.50." };
    if (amount) amounts[name] = amount.amountMinor;
  }
  const quantity = wholeNumber(text(form, "quantity"));
  if (quantity === undefined) return { ok: false, error: NOT_A_QUANTITY };
  try {
    const link = await merchantApi<PaymentLink>("/v1/payment_links", {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: {
        title,
        description: text(form, "description"),
        pricing: open ? "open" : "fixed",
        currency,
        ...amounts,
        ...(quantity ? { quantity } : {}),
      },
    });
    revalidatePath("/dashboard/links");
    return { ok: true, link, url: publicUrl(link, await siteOrigin()) };
  } catch (error) {
    return failure(error);
  }
}

// Sends only the fields the form has, so switching a link off does not touch its title.
export async function changePaymentLink(
  _prev: ActionResult<{ link: PaymentLink }>,
  form: FormData,
): Promise<ActionResult<{ link: PaymentLink }>> {
  const body: Record<string, unknown> = {};
  for (const field of ["title", "description"]) if (form.has(field)) body[field] = text(form, field);
  if (body.title === "") return { ok: false, error: "Say what you are selling." };
  if (form.has("active")) body.active = text(form, "active") === "true";
  if (form.has("quantity")) {
    const quantity = wholeNumber(text(form, "quantity"));
    if (quantity === undefined) return { ok: false, error: NOT_A_QUANTITY };
    body.quantity = quantity ?? 0; // no limit
  }
  const id = text(form, "linkId");
  try {
    const link = await merchantApi<PaymentLink>(`/v1/payment_links/${encodeURIComponent(id)}`, { method: "POST", body });
    revalidatePath(`/dashboard/links/${id}`);
    revalidatePath("/dashboard/links");
    return { ok: true, link };
  } catch (error) {
    return failure(error);
  }
}

const NOT_A_QUANTITY = "Enter how many you have as a whole number, or leave it blank for no limit.";

// null when left blank, undefined when it is not a whole number above zero.
function wholeNumber(typed: string): number | null | undefined {
  if (!typed) return null;
  return /^[1-9]\d{0,6}$/.test(typed) ? Number(typed) : undefined;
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
  const sale = text(form, "saleId");
  const currency = text(form, "currency").toUpperCase();
  const raw = text(form, "amount");
  const amount = raw ? parseMoney(raw, currency) : null;
  if (raw && !amount) return { ok: false, error: "Enter an amount more than zero, or leave it blank to refund everything left." };
  try {
    const refund = await merchantApi<Refund>(sale ? `/till/sales/${encodeURIComponent(sale)}/refunds` : `/v1/orders/${encodeURIComponent(id)}/refunds`, {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: { ...(amount ? { amount: amount.amountMinor } : {}), reason: text(form, "reason") || "requested_by_customer" },
    });
    revalidatePath(`/dashboard/orders/${id}`);
    revalidatePath("/till/sales");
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
    revalidatePath("/dashboard/webhooks", "layout");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function resendFailedWebhooks(_prev: ActionResult<{ count: number; more: boolean }>, form: FormData): Promise<ActionResult<{ count: number; more: boolean }>> {
  try {
    const { count, has_more } = await merchantApi<{ count: number; has_more: boolean }>(
      `/v1/webhook_endpoints/${encodeURIComponent(text(form, "endpointId"))}/resend_failed`,
      { method: "POST" },
    );
    revalidatePath("/dashboard/webhooks", "layout");
    return { ok: true, count, more: has_more };
  } catch (error) {
    return failure(error);
  }
}

export async function sendTestWebhook(_prev: ActionResult<{ delivery: WebhookDelivery }>, form: FormData): Promise<ActionResult<{ delivery: WebhookDelivery }>> {
  try {
    const delivery = await merchantApi<WebhookDelivery>(`/v1/webhook_endpoints/${encodeURIComponent(text(form, "endpointId"))}/test`, {
      method: "POST",
      body: { event_type: text(form, "eventType") },
    });
    return { ok: true, delivery };
  } catch (error) {
    return failure(error);
  }
}

// How a delivery went, or null while it is on its way.
export async function deliveryOutcome(endpointId: string, eventId: string): Promise<WebhookDeliveryDetail | null> {
  const path = `/v1/webhook_endpoints/${encodeURIComponent(endpointId)}/deliveries/${encodeURIComponent(eventId)}`;
  const delivery = await merchantApi<WebhookDeliveryDetail>(path);
  if (delivery.status === "pending") return null;
  revalidatePath("/dashboard/webhooks", "layout");
  return delivery;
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
  let url: string;
  try {
    const link = await merchantApi<{ url: string }>("/v1/account/onboarding_link", {
      method: "POST",
      body: {
        ...(submitted ? {} : { legal_name: legalName, support_email: email }),
        return_url: `${await siteOrigin()}/dashboard`,
      },
    });
    url = link.url;
  } catch (error) {
    return failure(error);
  }
  if (!/^https?:\/\//.test(url)) return { ok: false, error: "jwallet returned an onboarding link this page cannot open." };
  redirect(url);
}
