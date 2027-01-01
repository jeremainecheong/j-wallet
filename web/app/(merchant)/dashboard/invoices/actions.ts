"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { merchantApi } from "@/lib/merchant/api";
import type { InvoiceBody } from "@/lib/merchant/invoiceDraft";
import type { Invoice, InvoiceSettings } from "@/lib/merchant/invoices";
import { parseMoney } from "@/lib/money";

export type Changed = ActionResult<{ invoice: Invoice }>;

const path = (id: string, action = "") => `/v1/invoices/${encodeURIComponent(id)}${action}`;

async function change(id: string, action: string, body?: Record<string, unknown>, idempotencyKey?: string): Promise<Changed> {
  try {
    const invoice = await merchantApi<Invoice>(path(id, action), { method: "POST", body, idempotencyKey });
    revalidatePath("/dashboard/invoices", "layout");
    return { ok: true, invoice };
  } catch (error) {
    return failure(error);
  }
}

// Called as the shop types. The answer carries the tax and totals, worked out where they will be charged.
export async function saveDraft(id: string | null, key: string, body: InvoiceBody): Promise<Changed> {
  try {
    const invoice = await merchantApi<Invoice>(id ? path(id) : "/v1/invoices", { method: "POST", body, idempotencyKey: id ? undefined : key });
    return { ok: true, invoice };
  } catch (error) {
    return failure(error);
  }
}

// Both end a draft. The editor then goes on to another page and reads everything again there, so nothing is read again here: that
// would take the draft off the screen before the other page is there.
async function end(id: string, action: string, body?: Record<string, unknown>): Promise<Changed> {
  try {
    return { ok: true, invoice: await merchantApi<Invoice>(path(id, action), { method: "POST", body }) };
  } catch (error) {
    return failure(error);
  }
}
export const sendInvoice = async (_prev: Changed, form: FormData): Promise<Changed> => end(text(form, "id"), "/send", { email: text(form, "email") === "true" });
export const discardDraft = async (_prev: Changed, form: FormData): Promise<Changed> => end(text(form, "id"), "/discard");

export const cancelInvoice = async (_prev: Changed, form: FormData): Promise<Changed> => change(text(form, "id"), "/cancel");
export const remindCustomer = async (_prev: Changed, form: FormData): Promise<Changed> => change(text(form, "id"), "/remind");
export const removePayment = async (_prev: Changed, form: FormData): Promise<Changed> =>
  change(text(form, "id"), `/payments/${encodeURIComponent(text(form, "paymentId"))}/remove`);

export async function reschedule(_prev: Changed, form: FormData): Promise<Changed> {
  return change(text(form, "id"), "", { due_on: text(form, "dueOn"), remind: form.has("remind") });
}

export async function recordPayment(_prev: Changed, form: FormData): Promise<Changed> {
  const amount = parseMoney(text(form, "amount"), text(form, "currency").toUpperCase());
  if (!amount) return { ok: false, error: "Enter an amount more than zero, like 25 or 25.50." };
  if (BigInt(amount.amountMinor) > BigInt(text(form, "remaining"))) return { ok: false, error: "That is more than is left to pay." };
  const body = { amount: amount.amountMinor, method: text(form, "method"), paid_on: text(form, "paidOn") };
  return change(text(form, "id"), "/payments", body, text(form, "idempotencyKey"));
}

export async function saveInvoiceSettings(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const days = text(form, "dueDays");
  if (!/^\d{1,3}$/.test(days) || Number(days) > 365) return { ok: false, error: "Enter how many days customers have to pay, from 0 to 365." };
  try {
    const body = { address: text(form, "address"), note: text(form, "note"), due_days: Number(days), remind: form.has("remind") };
    await merchantApi<InvoiceSettings>("/invoicing/settings", { method: "POST", body });
    revalidatePath("/dashboard/invoices", "layout");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}
