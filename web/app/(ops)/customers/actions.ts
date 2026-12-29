"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { type ActionResult, text } from "@/lib/actionResult";
import { OpsApiError, OpsRefusal, OpsSignInRequired, opsRest } from "@/lib/ops/client";
import { customerPath, isCustomerKind } from "@/lib/ops/customers";
import { isUuid } from "@/lib/ops/format";

export async function stopProduct(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const fields = Object.fromEntries(["key", "product", "reason", "note"].map((name) => [name, text(form, name)]));
  return change(form, "stops", fields);
}

export async function allowProduct(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const stop = text(form, "stop_id");
  if (!isUuid(stop)) return { ok: false, error: "Reload the page and try again." };
  return change(form, `stops/${stop}/undo`);
}

// Core checks who is asking and what they may do; this only carries the request.
async function change(form: FormData, path: string, body?: Record<string, string>): Promise<ActionResult> {
  const kind = text(form, "kind");
  const id = text(form, "id");
  if (!isCustomerKind(kind) || !isUuid(id)) return { ok: false, error: "Reload the page and try again." };
  try {
    await opsRest(`/ops${customerPath(kind, id)}/${path}`, { method: "POST", body });
  } catch (error) {
    if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
    if (!(error instanceof OpsApiError)) console.error(error);
    // Without an answer the stop may or may not be on; the form keeps its key, so sending it again is safe.
    return { ok: false, error: error instanceof OpsRefusal ? error.message : "We did not hear back. Try again, it will not happen twice." };
  }
  revalidatePath(customerPath(kind, id), "layout");
  return { ok: true };
}
