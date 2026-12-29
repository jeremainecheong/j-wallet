"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { ApiError, type EdgeRequest } from "@/lib/edge";
import { customersApi } from "@/lib/merchant/customersApi";

const PAGE = "/dashboard/customers";

async function change(path: string, init: EdgeRequest): Promise<ActionResult> {
  try {
    await customersApi(path, init);
    revalidatePath(PAGE, "layout");
    return { ok: true };
  } catch (error) {
    if (error instanceof ApiError && error.code === "nobody_to_message") {
      return { ok: false, error: "Nobody here can get a message now: they have not agreed to it, or heard from you in the last 7 days." };
    }
    if (error instanceof ApiError && error.code === "customer_not_reachable") {
      return { ok: false, error: "This customer has not agreed to messages, or changed their mind." };
    }
    return failure(error);
  }
}

export async function setLapsedDays(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return change("customers/lapsed_days", { method: "PUT", body: { days: text(form, "days") } });
}

export async function addNote(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return change(`customers/${encodeURIComponent(text(form, "customer"))}/notes`, { method: "POST", body: { body: text(form, "body") } });
}

export async function removeNote(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return change(`customers/${encodeURIComponent(text(form, "customer"))}/notes/${encodeURIComponent(text(form, "id"))}`, { method: "DELETE" });
}

const words = (form: FormData) => ({ title: text(form, "title"), body: text(form, "body"), payment_link_id: text(form, "payment_link_id"), shows_reward: text(form, "shows_reward") === "on" });

export async function sendMessage(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  const body = { ...words(form), audience: text(form, "audience"), customer_id: text(form, "customer_id") };
  return change("customer_messages", { method: "POST", idempotencyKey: text(form, "idempotencyKey"), body });
}

export async function setAutomatic(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  const moment = encodeURIComponent(text(form, "moment"));
  return change(`customer_messages/automatic/${moment}`, { method: "PUT", body: { ...words(form), after_visits: text(form, "after_visits"), after_days: text(form, "after_days") } });
}

export async function stopAutomatic(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return change(`customer_messages/automatic/${encodeURIComponent(text(form, "moment"))}`, { method: "DELETE" });
}
