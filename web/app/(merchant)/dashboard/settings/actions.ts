"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { NO_RATE, parsePercent, type TaxSettings } from "@/lib/tax";
import { currentTeam, teamApi } from "@/lib/team/api";

async function changeTax(path: string, init: { method: "PUT" | "POST" | "DELETE"; body?: Record<string, unknown> }): Promise<ActionResult> {
  try {
    const { organisation, merchantId } = await currentTeam();
    await teamApi<TaxSettings>(`/app/organisations/${organisation.id}/tax${path}?merchant_id=${merchantId}`, init);
    revalidatePath("/dashboard/settings");
    revalidatePath("/till", "layout");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function saveTaxSettings(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  const chosen = text(form, "defaultRate");
  const body = { default_rate: chosen === NO_RATE ? "" : chosen, inclusive: text(form, "inclusive"), number: text(form, "number") };
  return changeTax("", { method: "PUT", body });
}

export async function saveTaxRate(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  const percent_ppm = parsePercent(text(form, "percent"));
  if (percent_ppm === null) return { ok: false, error: "Enter a percent up to 50, like 8.875." };
  const id = text(form, "id");
  return changeTax(id ? `/rates/${encodeURIComponent(id)}` : "/rates", { method: "POST", body: { name: text(form, "name"), percent_ppm } });
}

export async function archiveTaxRate(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  return changeTax(`/rates/${encodeURIComponent(text(form, "id"))}`, { method: "DELETE" });
}
