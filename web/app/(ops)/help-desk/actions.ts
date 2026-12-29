"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { type ActionResult, text } from "@/lib/actionResult";
import { OpsApiError, OpsRefusal, OpsSignInRequired, opsRest } from "@/lib/ops/client";
import { isUuid } from "@/lib/ops/format";

export async function answerQuestion(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  return write(form, "answers", { key: text(form, "key"), body: text(form, "body"), internal: text(form, "how") === "note" });
}

export async function closeQuestion(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  return write(form, "close", {});
}

// Core checks who is asking and what they may do.
async function write(form: FormData, what: string, body: Record<string, unknown>): Promise<ActionResult> {
  const id = text(form, "id");
  if (!isUuid(id)) return { ok: false, error: "Reload the page and try again." };
  try {
    await opsRest(`/ops/help/${id}/${what}`, { method: "POST", body });
  } catch (error) {
    if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
    if (!(error instanceof OpsApiError)) console.error(error);
    return { ok: false, error: error instanceof OpsRefusal ? error.message : "We did not hear back. Try again, it will not be sent twice." };
  }
  revalidatePath("/help-desk", "layout");
  return { ok: true };
}
