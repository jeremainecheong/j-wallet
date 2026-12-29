"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { ACCOUNTS } from "@/lib/reports/books";
import { currentTeam, teamApi } from "@/lib/team/api";

export async function saveTimeZone(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    const { organisation, merchantId } = await currentTeam();
    await teamApi(`/app/organisations/${organisation.id}/reports/time_zone?merchant_id=${merchantId}`, { method: "PUT", body: { time_zone: text(form, "timeZone") } });
    revalidatePath("/dashboard/reports");
    revalidatePath("/dashboard/settings");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function saveBooks(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const accounts = Object.fromEntries(ACCOUNTS.map(([key]) => [key, text(form, key)]));
    const body = { program: text(form, "program"), untaxed: text(form, "untaxed"), accounts };
    await teamApi(`/app/organisations/${organisation.id}/reports/books?merchant_id=${merchantId}`, { method: "PUT", body });
    revalidatePath("/dashboard/reports/accounting");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function saveReportEmails(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const body = { every: form.getAll("every").map(String) };
    await teamApi(`/app/organisations/${organisation.id}/reports/emails?merchant_id=${merchantId}`, { method: "PUT", body });
    revalidatePath("/dashboard/reports");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}
