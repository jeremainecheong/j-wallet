"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { merchantApi } from "@/lib/merchant/api";
import type { PassUse, Plan, Subscriber } from "@/lib/merchant/subscriptions";
import { parseMoney } from "@/lib/money";
import { siteOrigin } from "@/lib/origin";

type NewPlan = ActionResult<{ plan: Plan; url: string }>;
type ChangedPlan = ActionResult<{ plan: Plan }>;
type UsedPass = ActionResult<{ use: PassUse }>;
type ChangedSubscriber = ActionResult<{ subscriber: Subscriber }>;

const refresh = () => revalidatePath("/dashboard/subscriptions", "layout");
const whole = (typed: string) => (/^\d{1,4}$/.test(typed) ? Number(typed) : null);

export async function createPlan(_previous: NewPlan, form: FormData): Promise<NewPlan> {
  const name = text(form, "name");
  if (!name) return { ok: false, error: "Give it a name." };
  const amount = parseMoney(text(form, "amount"), "USD");
  if (!amount) return { ok: false, error: "Enter a price more than zero, like 24 or 24.50." };
  // "month:2" is every two months.
  const [unit, count] = text(form, "period").split(":");
  const trial = whole(text(form, "trial_days") || "0");
  if (trial === null) return { ok: false, error: "Enter the free days as a whole number, or leave it blank." };
  const includes = text(form, "includes");
  const uses = whole(text(form, "includes_count") || "1");
  if (includes && (!uses || uses > 100)) return { ok: false, error: "Enter how many are included as a number from 1 to 100." };
  try {
    const plan = await merchantApi<Plan>("/v1/subscription_plans", {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: {
        name, description: text(form, "description"), amount: amount.amountMinor, currency: "USD", period_unit: unit, period_count: Number(count) || 1, trial_days: trial,
        switchable: form.has("switchable"),
        ...(includes ? { includes: { name: includes, count: uses, every: text(form, "includes_every") || "day" } } : {}),
      },
    });
    refresh();
    return { ok: true, plan, url: `${await siteOrigin()}${new URL(plan.url).pathname}` };
  } catch (error) {
    return failure(error);
  }
}

// Sends only the fields the form has, so closing a plan does not touch its name.
export async function changePlan(_previous: ChangedPlan, form: FormData): Promise<ChangedPlan> {
  const body: Record<string, string | boolean> = Object.fromEntries(["name", "description", "status"].filter((field) => form.has(field)).map((field) => [field, text(form, field)]));
  // The browser leaves an unticked box out, so the form says that it had one.
  if (form.has("asks_switchable")) body.switchable = form.has("switchable");
  if (body.name === "") return { ok: false, error: "Give it a name." };
  try {
    const plan = await merchantApi<Plan>(`/v1/subscription_plans/${encodeURIComponent(text(form, "id"))}`, { method: "POST", body });
    refresh();
    return { ok: true, plan };
  } catch (error) {
    return failure(error);
  }
}

// For a member without their phone.
export async function handOver(_previous: UsedPass, form: FormData): Promise<UsedPass> {
  try {
    const use = await merchantApi<PassUse>(`/v1/subscriptions/${encodeURIComponent(text(form, "id"))}/use`, { method: "POST", idempotencyKey: text(form, "idempotencyKey") });
    refresh();
    return { ok: true, use };
  } catch (error) {
    return failure(error);
  }
}

export async function changeSubscriber(_previous: ChangedSubscriber, form: FormData): Promise<ChangedSubscriber> {
  const action = text(form, "action");
  if (!["cancel", "pause", "resume"].includes(action)) return { ok: false, error: "Unknown action." };
  const body = action === "cancel" ? { immediately: text(form, "when") === "now" } : action === "pause" ? { months: whole(text(form, "months")) ?? 0 } : {};
  try {
    const subscriber = await merchantApi<Subscriber>(`/v1/subscriptions/${encodeURIComponent(text(form, "id"))}/${action}`, { method: "POST", body });
    refresh();
    return { ok: true, subscriber };
  } catch (error) {
    return failure(error);
  }
}
