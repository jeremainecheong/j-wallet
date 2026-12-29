"use server";

import { redirect } from "next/navigation";
import { text } from "@/lib/actionResult";
import { OpsApiError, OpsRefusal, OpsSignInRequired, opsRest } from "@/lib/ops/client";
import type { DeletedAccount } from "@/lib/ops/personalData";

export type LookUp = { found: DeletedAccount } | { error: string } | null;

// Core checks the role and writes the look-up and its reason to the audit log.
export async function lookUp(_previous: LookUp, form: FormData): Promise<LookUp> {
  try {
    const body = { account: text(form, "account"), reason: text(form, "reason") };
    return { found: await opsRest<DeletedAccount>("/ops/personal-data/lookups", { method: "POST", body }) };
  } catch (error) {
    if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
    if (!(error instanceof OpsApiError)) console.error(error);
    return { error: error instanceof OpsRefusal ? error.message : "We did not hear back. Try again." };
  }
}
