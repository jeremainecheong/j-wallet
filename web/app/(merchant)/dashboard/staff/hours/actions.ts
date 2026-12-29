"use server";

import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { Shift } from "@/lib/merchant/hours";
import { currentTeam, teamApi } from "@/lib/team/api";

type Changed = ActionResult<{ shift: Shift }>;

async function change(id: string, init: { method: "POST" | "PATCH" | "DELETE"; body?: Record<string, unknown> }): Promise<Changed> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const one = id && `/${encodeURIComponent(id)}`;
    return { ok: true, shift: await teamApi<Shift>(`/app/organisations/${organisation.id}/shifts${one}?merchant_id=${merchantId}`, init) };
  } catch (error) {
    return failure(error);
  }
}

export async function saveShift(_previous: Changed, form: FormData): Promise<Changed> {
  const body = { staff: text(form, "staff"), location: text(form, "location"), started: text(form, "started"), ended: text(form, "ended") };
  if (!body.staff) return { ok: false, error: "Choose who worked." };
  if (!body.started) return { ok: false, error: "Say when they started." };
  const id = text(form, "id");
  return change(id, { method: id ? "PATCH" : "POST", body });
}

export async function removeShift(_previous: Changed, form: FormData): Promise<Changed> {
  return change(text(form, "id"), { method: "DELETE" });
}
