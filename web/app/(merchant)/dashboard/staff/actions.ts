"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { StaffMember } from "@/lib/merchant/staff";
import { currentTeam, teamApi } from "@/lib/team/api";

export async function setRules(clock: boolean, shareTips: boolean): Promise<ActionResult> {
  try {
    const { organisation, merchantId } = await currentTeam();
    await teamApi(`/app/organisations/${organisation.id}/staff_settings?merchant_id=${merchantId}`, { method: "PATCH", body: { clock, share_tips: shareTips } });
    revalidatePath("/dashboard/staff");
    revalidatePath("/till/staff");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

type Changed = ActionResult<{ person: StaffMember }>;

async function change(id: string, init: { method: "POST" | "PATCH" | "DELETE"; body?: Record<string, unknown> }): Promise<Changed> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const one = id && `/${encodeURIComponent(id)}`;
    const person = await teamApi<StaffMember>(`/app/organisations/${organisation.id}/staff${one}?merchant_id=${merchantId}`, init);
    revalidatePath("/dashboard/staff");
    revalidatePath("/till/staff");
    return { ok: true, person };
  } catch (error) {
    return failure(error);
  }
}

export async function saveStaff(_previous: Changed, form: FormData): Promise<Changed> {
  const id = text(form, "id");
  const body = { name: text(form, "name"), pin: text(form, "pin"), locations: form.getAll("location").map(String) };
  if (body.pin && !/^\d{4}$/.test(body.pin)) return { ok: false, error: "A PIN is four digits." };
  return change(id, { method: id ? "PATCH" : "POST", body });
}

export async function removeStaff(_previous: Changed, form: FormData): Promise<Changed> {
  return change(text(form, "id"), { method: "DELETE" });
}
