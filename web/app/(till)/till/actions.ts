"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { parseMoney } from "@/lib/money";
import { tillApi, tillTeam } from "@/lib/till/api";
import type { Till, TillItem } from "@/lib/till/types";

async function change<T>(path: string, body: Record<string, unknown> = {}): Promise<T> {
  const { merchantId } = await tillTeam();
  const done = await tillApi<T>(path, merchantId, { method: "POST", body });
  revalidatePath("/till", "layout");
  return done;
}

export async function saveItem(_prev: ActionResult<{ item: TillItem }>, form: FormData): Promise<ActionResult<{ item: TillItem }>> {
  const price = parseMoney(text(form, "price"), text(form, "currency") || "USD");
  if (!price) return { ok: false, error: "Enter a price like 4.50." };
  try {
    const id = text(form, "id");
    const item = await change<TillItem>(id ? `/items/${encodeURIComponent(id)}` : "/items", {
      name: text(form, "name"),
      price: Number(price.amountMinor),
      tax_rate: text(form, "taxRate").replace(/^usual$/, ""),
    });
    return { ok: true, item };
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
