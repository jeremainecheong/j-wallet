"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { text, type ActionResult } from "@/lib/actionResult";
import { parseMoney } from "@/lib/money";
import { OpsApiError, opsFetch } from "@/lib/ops/client";
import { SIGNALS } from "@/lib/ops/risk";
import { opsSession } from "@/lib/ops/session";

export type Trial = { checked: number; matched: number; matched_amount: number; currency: string; fraud: number; unchanged: number };

const LOST = "We could not do that just now. Try again.";
const refuse = (error: string) => ({ ok: false, error }) as const;

// Sends one change as the signed-in operator. Core decides whether they may.
async function send<T extends object>(path: string, method: "POST" | "DELETE", body?: unknown): Promise<Exclude<ActionResult<T>, null>> {
  const session = await opsSession();
  if (!session) redirect("/ops/sign-in");
  let response: Response;
  try {
    response = await opsFetch(`/ops/risk/${path}`, { method, body, session });
  } catch (error) {
    if (!(error instanceof OpsApiError)) console.error(error);
    return { ok: false, error: LOST, retry: true };
  }
  if (response.status === 401) redirect("/ops/sign-in");
  const answer = response.status === 204 ? {} : await response.json().catch(() => null);
  if (!response.ok || !answer) return { ok: false, error: answer?.error?.message ?? LOST, retry: response.status >= 500 };
  revalidatePath("/risk", "layout");
  return { ok: true, ...(answer as T) };
}

export async function decideReview(_previous: ActionResult<{ status: string }>, form: FormData): Promise<ActionResult<{ status: string }>> {
  const decision = text(form, "decision");
  if (decision !== "approve" && decision !== "decline") return refuse("Choose one of the two.");
  return send<{ status: string }>(`reviews/${encodeURIComponent(text(form, "id"))}/decision`, "POST", {
    approve: decision === "approve",
    note: text(form, "note"),
    remember: form.getAll(`remember_${decision}`).map(String),
  });
}

export async function addEntry(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  if (!text(form, "value")) return refuse("Enter who this is about.");
  return send("entries", "POST", { kind: text(form, "kind"), value: text(form, "value"), trust: text(form, "treatment") === "TRUST", note: text(form, "note") });
}

export async function removeEntry(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return send(`entries/${encodeURIComponent(text(form, "id"))}`, "DELETE");
}

export async function removeRule(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return send(`rules/${encodeURIComponent(text(form, "id"))}`, "DELETE");
}

// Trying a rule shows what it would have done; only then can it be switched on.
export async function saveRule(_previous: ActionResult<{ trial?: Trial }>, form: FormData): Promise<ActionResult<{ trial?: Trial }>> {
  const signals = form.getAll("signal").map(String);
  const values = form.getAll("value").map(String);
  const comparisons = form.getAll("op").map(String);
  const conditions = [];
  for (const [index, signal] of signals.entries()) {
    const unit = SIGNALS[signal]?.[1];
    if (!unit) return refuse("Choose what each condition is about.");
    const typed = values[index]?.trim() ?? "";
    const value = unit === "yes_no" ? typed === "yes" : unit === "money" ? Number(parseMoney(typed, "USD")?.amountMinor ?? NaN) : typed === "" ? NaN : Number(typed);
    if (typeof value === "number" && !(value >= 0)) return refuse(`Enter a number for "${SIGNALS[signal][0]}".`);
    conditions.push({ signal, op: unit === "yes_no" ? "is" : comparisons[index], value });
  }
  const rule = { name: text(form, "name"), operation: text(form, "operation"), do: text(form, "do"), conditions };
  if (!rule.name) return refuse("Give the rule a name. Staff see it as the reason.");
  if (text(form, "step") === "add") return send("rules", "POST", rule);
  const tried = await send<Trial>("rules/try", "POST", rule);
  return tried.ok ? { ok: true, trial: tried } : tried;
}
