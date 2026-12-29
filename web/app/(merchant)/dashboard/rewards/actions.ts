"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { RewardsReport } from "@/lib/merchant/rewards";
import { currentTeam, teamApi } from "@/lib/team/api";

async function change(init: { method: "PUT" | "DELETE"; body?: Record<string, unknown> }): Promise<ActionResult> {
  try {
    const { organisation, merchantId } = await currentTeam();
    await teamApi<RewardsReport>(`/app/organisations/${organisation.id}/rewards?merchant_id=${merchantId}`, init);
    revalidatePath("/dashboard/rewards");
    return { ok: true };
  } catch (error) {
    return failure(error);
  }
}

export async function saveRewards(_previous: ActionResult, form: FormData): Promise<ActionResult> {
  const names = ["kind", "currency", "every", "reward_amount", "percent_bps", "min_purchase", "expiry_months"];
  return change({ method: "PUT", body: Object.fromEntries(names.map((name) => [name, text(form, name)])) });
}

export async function stopRewards(): Promise<ActionResult> {
  return change({ method: "DELETE" });
}
