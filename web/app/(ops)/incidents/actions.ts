"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { type ActionResult, text } from "@/lib/actionResult";
import { OpsApiError, OpsRefusal, OpsSignInRequired, opsRest } from "@/lib/ops/client";
import { isUuid } from "@/lib/ops/format";

export async function openIncident(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const kind = text(form, "kind");
  const times = kind === "MAINTENANCE" ? { starts_at: Number(text(form, "starts_at")) || 0, ends_at: Number(text(form, "ends_at")) || 0 } : {};
  const fields = Object.fromEntries(["key", "kind", "title", "level", "body"].map((name) => [name, text(form, name)]));
  return write("/ops/incidents", { ...fields, ...times, components: form.getAll("components").map(String) });
}

export async function updateIncident(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const id = text(form, "incident");
  if (!isUuid(id)) return { ok: false, error: "Reload the page and try again." };
  return write(`/ops/incidents/${id}/updates`, Object.fromEntries(["key", "stage", "body"].map((name) => [name, text(form, name)])));
}

// Core checks who is asking, what they may do and what they wrote.
async function write(path: string, body: Record<string, unknown>): Promise<ActionResult> {
  try {
    await opsRest(path, { method: "POST", body });
  } catch (error) {
    if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
    if (!(error instanceof OpsApiError)) console.error(error);
    // The form keeps its key, so sending it again is safe.
    return { ok: false, error: error instanceof OpsRefusal ? error.message : "We did not hear back. Try again, it will not be posted twice." };
  }
  revalidatePath("/incidents");
  return { ok: true };
}
