"use server";

import { revalidatePath } from "next/cache";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import type { Billing } from "@/lib/billing/types";
import { currentTeam, teamApi } from "@/lib/team/api";

const billingPath = async () => `/app/organisations/${(await currentTeam()).organisation.id}/billing`;

// Where the payment page sends the person back to.
async function returnUrl(): Promise<string> {
  const head = await headers();
  const host = head.get("x-forwarded-host") ?? head.get("host") ?? "localhost:3000";
  return `${head.get("x-forwarded-proto") ?? "http"}://${host}/dashboard/billing`;
}

function open(url: string): never {
  if (!/^https?:\/\//.test(url)) throw new Error("billing answered with a link this page cannot open");
  redirect(url);
}

// Moves to a plan. The first paid one goes through a payment page; after
// that the saved card is used and the answer is the new state.
export async function choosePlan(
  _prev: ActionResult<{ billing: Billing }>,
  form: FormData,
): Promise<ActionResult<{ billing: Billing }>> {
  try {
    const answer = await teamApi<Billing | { url: string }>(`${await billingPath()}/plan`, {
      method: "POST",
      body: { plan: text(form, "plan"), return_url: await returnUrl() },
    });
    if ("url" in answer) open(answer.url);
    revalidatePath("/dashboard/billing");
    return { ok: true, billing: answer };
  } catch (error) {
    return failure(error);
  }
}

export async function openPortal(): Promise<ActionResult> {
  try {
    const { url } = await teamApi<{ url: string }>(`${await billingPath()}/portal`, {
      method: "POST",
      body: { return_url: await returnUrl() },
    });
    open(url);
  } catch (error) {
    return failure(error);
  }
}

// After paying: reads the subscription again, so the new plan shows at once.
export async function syncBilling(): Promise<{ plan: string } | null> {
  try {
    const billing = await teamApi<Billing>(`${await billingPath()}/sync`, { method: "POST", body: {} });
    revalidatePath("/dashboard/billing");
    return billing.status === "free" ? null : { plan: billing.plan.name };
  } catch (error) {
    failure(error);
    return null;
  }
}
