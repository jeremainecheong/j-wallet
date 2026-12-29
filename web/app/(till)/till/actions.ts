"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { parseMoney } from "@/lib/money";
import { tillApi, tillTeam } from "@/lib/till/api";
import { readOptions } from "@/lib/products/form";
import type { Product } from "@/lib/products/types";
import type { Till } from "@/lib/till/types";

async function change<T>(path: string, body: Record<string, unknown> = {}): Promise<T> {
  const { merchantId } = await tillTeam();
  const done = await tillApi<T>(path, merchantId, { method: "POST", body });
  revalidatePath("/till", "layout");
  return done;
}

export async function saveItem(_prev: ActionResult<{ item: Product }>, form: FormData): Promise<ActionResult<{ item: Product }>> {
  const currency = text(form, "currency") || "USD";
  const price = parseMoney(text(form, "price"), currency);
  if (!price) return { ok: false, error: "Enter a price like 4.50." };
  const read = readOptions(text(form, "options"), currency);
  if ("error" in read) return { ok: false, error: read.error };
  const seen = text(form, "seen");
  try {
    const id = text(form, "id");
    const item = await change<Product>(id ? `/items/${encodeURIComponent(id)}` : "/items", {
      name: text(form, "name"),
      price: Number(price.amountMinor),
      description: text(form, "description"),
      category: text(form, "category"),
      photo: text(form, "photo"),
      options: read.options,
      stock: form.get("counted") ? { count: Number(text(form, "stock")), ...(seen && { seen: Number(seen) }) } : null,
      online: form.get("online") !== null,
      tax_rate: text(form, "taxRate").replace(/^usual$/, ""),
    });
    return { ok: true, item };
  } catch (error) {
    return failure(error);
  }
}

// count null stops counting. seen is what the screen showed, so a sale made meanwhile still counts.
export async function setStock(id: string, count: number | null, seen: number | null): Promise<ActionResult<{ stock: number | null }>> {
  try {
    const { stock } = await change<Product>(`/items/${encodeURIComponent(id)}/stock`, { count, seen });
    return { ok: true, stock };
  } catch (error) {
    return failure(error);
  }
}

// A picture made small by the browser, in base64.
export async function addPhoto(image: string): Promise<ActionResult<{ id: string }>> {
  try {
    const { merchantId } = await tillTeam();
    return { ok: true, id: (await tillApi<{ id: string }>("/photos", merchantId, { method: "POST", body: { image } })).id };
  } catch (error) {
    return failure(error);
  }
}

export async function removeItem(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await change(`/items/${encodeURIComponent(text(form, "id"))}/archive`);
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function setTips(tips: boolean): Promise<ActionResult> {
  try {
    await change<Till>("/settings", { tips });
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}
