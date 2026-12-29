"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { GiftShopSettings } from "@/lib/merchant/giftCards";
import { currentTeam, teamApi } from "@/lib/team/api";

export async function sellGiftCards(_previous: ActionResult<GiftShopSettings>, form: FormData): Promise<ActionResult<GiftShopSettings>> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const body = { enabled: text(form, "enabled") === "true" };
    const shop = await teamApi<GiftShopSettings>(`/app/organisations/${organisation.id}/gift_cards?merchant_id=${merchantId}`, { method: "PUT", body });
    revalidatePath("/dashboard/gift-cards");
    return { ok: true, ...shop };
  } catch (error) {
    return failure(error);
  }
}
