"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { Location } from "@/lib/merchant/locations";
import type { Register } from "@/lib/till/types";
import { currentTeam, teamApi } from "@/lib/team/api";

type Changed = ActionResult<{ location: Location }>;
type ChangedTill = ActionResult<{ till: Register }>;
type Request = { method: "POST" | "PATCH" | "DELETE"; body?: Record<string, unknown> };

async function send<T>(what: "locations" | "tills", id: string, init: Request): Promise<T> {
  const { organisation, merchantId } = await currentTeam();
  const one = id && `/${encodeURIComponent(id)}`;
  const answer = await teamApi<T>(`/app/organisations/${organisation.id}/${what}${one}?merchant_id=${merchantId}`, init);
  revalidatePath("/dashboard/locations");
  return answer;
}

async function change(id: string, init: Request): Promise<Changed> {
  try {
    return { ok: true, location: await send<Location>("locations", id, init) };
  } catch (error) {
    return failure(error);
  }
}

async function changeTill(id: string, init: Request): Promise<ChangedTill> {
  try {
    return { ok: true, till: await send<Register>("tills", id, init) };
  } catch (error) {
    return failure(error);
  }
}

export async function saveTill(_previous: ChangedTill, form: FormData): Promise<ChangedTill> {
  const id = text(form, "id");
  return changeTill(id, { method: id ? "PATCH" : "POST", body: { name: text(form, "name"), location: text(form, "location") } });
}

export async function closeTill(_previous: ChangedTill, form: FormData): Promise<ChangedTill> {
  return changeTill(text(form, "id"), { method: "DELETE" });
}

export async function saveLocation(_previous: Changed, form: FormData): Promise<Changed> {
  const id = text(form, "id");
  return change(id, { method: id ? "PATCH" : "POST", body: { name: text(form, "name"), address: text(form, "address") } });
}

export async function closeLocation(_previous: Changed, form: FormData): Promise<Changed> {
  return change(text(form, "id"), { method: "DELETE" });
}
