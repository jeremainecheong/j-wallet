"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { type ActionResult, text } from "@/lib/actionResult";
import { OpsApiError, OpsRefusal, OpsSignInRequired, opsRest } from "@/lib/ops/client";
import { customerPath } from "@/lib/ops/customers";
import { featurePath, isFeatureKey } from "@/lib/ops/features";
import { isUuid } from "@/lib/ops/format";

// Core checks who is asking and what they may do. Making a change twice changes nothing the second time.
export async function changeFeature(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const key = text(form, "key");
  if (!isFeatureKey(key)) return { ok: false, error: "Reload the page and try again." };
  const body = Object.fromEntries(["change", "version", "percentage", "merchant_id", "note"].map((name) => [name, text(form, name)]));
  try {
    await opsRest(`/ops${featurePath(key)}/changes`, { method: "POST", body });
  } catch (error) {
    if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
    if (!(error instanceof OpsApiError)) console.error(error);
    // Somebody was faster: the page should show what they did.
    if (error instanceof OpsRefusal && error.code === "CHANGED") revalidatePath(featurePath(key));
    return { ok: false, error: error instanceof OpsRefusal ? error.message : "We did not hear back. Try again, it will not happen twice." };
  }
  revalidatePath("/features", "layout");
  if (isUuid(body.merchant_id)) revalidatePath(customerPath("merchant", body.merchant_id), "layout");
  return { ok: true };
}
