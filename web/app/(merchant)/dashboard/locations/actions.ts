"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { Location } from "@/lib/merchant/locations";
import { currentTeam, teamApi } from "@/lib/team/api";

type Changed = ActionResult<{ location: Location }>;

async function change(id: string, init: { method: "POST" | "PATCH" | "DELETE"; body?: Record<string, unknown> }): Promise<Changed> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const one = id && `/${encodeURIComponent(id)}`;
    const location = await teamApi<Location>(`/app/organisations/${organisation.id}/locations${one}?merchant_id=${merchantId}`, init);
    revalidatePath("/dashboard/locations");
    return { ok: true, location };
  } catch (error) {
    return failure(error);
  }
}

export async function saveLocation(_previous: Changed, form: FormData): Promise<Changed> {
  const id = text(form, "id");
  return change(id, { method: id ? "PATCH" : "POST", body: { name: text(form, "name"), address: text(form, "address") } });
}

export async function closeLocation(_previous: Changed, form: FormData): Promise<Changed> {
  return change(text(form, "id"), { method: "DELETE" });
}
