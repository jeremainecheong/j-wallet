"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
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
