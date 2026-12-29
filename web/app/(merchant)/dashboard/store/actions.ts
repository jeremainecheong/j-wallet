"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { readWeek } from "@/lib/store/hours";
import type { StoreSettings } from "@/lib/store/types";
import { tillApi, tillTeam } from "@/lib/till/api";

type Saved = ActionResult<{ store: StoreSettings }>;

async function send(body: Record<string, unknown>): Promise<Saved> {
  try {
    const { merchantId } = await tillTeam();
    const { store } = await tillApi<{ store: StoreSettings }>("/store", merchantId, { method: "POST", body });
    revalidatePath("/dashboard/store");
    return { ok: true, store };
  } catch (error) {
    const result = failure(error);
    return { ...result, error: `${result.error[0].toUpperCase()}${result.error.slice(1)}${/[.!?]$/.test(result.error) ? "" : "."}` };
  }
}

const refuse = (error: string): Saved => ({ ok: false, error });
const whole = (value: string) => (/^\d{1,4}$/.test(value) ? Number(value) : null);

export async function saveStore(_previous: Saved, form: FormData): Promise<Saved> {
  const week = readWeek(text(form, "hours"));
  if ("error" in week) return refuse(week.error);
  const prep = whole(text(form, "prep_minutes"));
  if (prep === null || prep > 240) return refuse("Enter how many minutes an order takes, like 10. The most is 240.");
  const limit = text(form, "slot_limit");
  if (limit && !(whole(limit)! >= 1 && whole(limit)! <= 1000)) return refuse("Enter how many orders you can make at once, like 6, or leave it empty.");
  return send({
    // Nothing to send before the first save, which makes one from the shop's name.
    ...(form.has("slug") && { slug: text(form, "slug") }),
    about: text(form, "about"),
    photo: text(form, "photo"),
    // One or the other: a location brings its own address.
    location: text(form, "location").replace(/^none$/, ""),
    address: text(form, "address"),
    pickup_note: text(form, "pickup_note"),
    hours: week.hours,
    closed_dates: form.getAll("closed_dates").map(String).filter(Boolean),
    prep_minutes: prep,
    slot_minutes: Number(text(form, "slot_minutes")),
    slot_limit: limit ? Number(limit) : null,
    days_ahead: Number(text(form, "days_ahead")),
    time_zone: text(form, "time_zone"),
  });
}

export async function publishStore(_previous: Saved, form: FormData): Promise<Saved> {
  return send({ published: text(form, "published") === "true" });
}
