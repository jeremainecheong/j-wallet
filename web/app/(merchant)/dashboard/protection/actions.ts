"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { parseMoney } from "@/lib/money";
import { LEVELS } from "@/lib/merchant/protection";
import { currentTeam, teamApi } from "@/lib/team/api";

const refuse = (error: string): ActionResult => ({ ok: false, error });

export async function saveProtection(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  const strictness = text(form, "strictness");
  if (!LEVELS.some(({ value }) => value === strictness)) return refuse("Choose how careful to be.");
  const typed = text(form, "limited") === "on" ? text(form, "guest_limit") : "";
  const limit = typed ? parseMoney(typed, text(form, "currency") || "USD") : null;
  if (text(form, "limited") === "on" && !limit) return refuse("Enter the most somebody may pay without signing in, like 100.");
  try {
    const { organisation, merchantId } = await currentTeam();
    await teamApi(`/app/organisations/${organisation.id}/protection?merchant_id=${merchantId}`, {
      method: "PUT",
      body: { strictness, guest_limit: limit?.amountMinor ?? "" },
    });
    revalidatePath("/dashboard/protection");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}
