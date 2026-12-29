"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { currentTeam, teamApi } from "@/lib/team/api";
import { clearSession, setOpenMerchant } from "@/lib/team/session";
import { pickTeam } from "@/lib/team/team";
import type { Invite } from "@/lib/team/types";

// These requests carry no idempotency key, so never promise that sending one
// again is safe.
const refused = (error: unknown) => ({ ok: false as const, error: failure(error).error });

const id = (form: FormData, name: string) => encodeURIComponent(text(form, name));
const organisationPath = async () => `/app/organisations/${(await currentTeam()).organisation.id}`;

const NOWHERE = "Choose at least one location.";

// Where a manager or cashier may be, as the role picker sends it.
function places(form: FormData): { locations?: string[] } {
  if (text(form, "where") !== "some") return {};
  return { locations: form.getAll("location").map(String) };
}

export async function openBusiness(merchantId: string): Promise<void> {
  const profile = await currentTeam();
  // Only a business this person has; anything else opens their first one.
  const team = pickTeam(profile, String(merchantId));
  if (team) await setOpenMerchant(team.merchantId);
  redirect("/dashboard");
}

export async function inviteMember(_prev: ActionResult<{ invite: Invite }>, form: FormData): Promise<ActionResult<{ invite: Invite }>> {
  const where = places(form);
  if (where.locations?.length === 0) return { ok: false, error: NOWHERE };
  try {
    const invite = await teamApi<Invite>(`${await organisationPath()}/invites`, {
      method: "POST",
      body: { email: text(form, "email"), role: text(form, "role"), ...where },
    });
    revalidatePath("/dashboard/team");
    return { ok: true, invite };
  } catch (error) {
    return refused(error);
  }
}

export async function withdrawInvite(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await teamApi(`${await organisationPath()}/invites/${id(form, "inviteId")}`, { method: "DELETE" });
    revalidatePath("/dashboard/team");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function changeRole(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const where = places(form);
  if (where.locations?.length === 0) return { ok: false, error: NOWHERE };
  try {
    await teamApi(`${await organisationPath()}/members/${id(form, "memberId")}`, { method: "PATCH", body: { role: text(form, "role"), ...where } });
    revalidatePath("/dashboard/team");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function removeMember(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await teamApi(`${await organisationPath()}/members/${id(form, "memberId")}`, { method: "DELETE" });
    revalidatePath("/dashboard/team");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function leaveTeam(): Promise<ActionResult> {
  try {
    const { user } = await currentTeam();
    await teamApi(`${await organisationPath()}/members/${user.id}`, { method: "DELETE" });
  } catch (error) {
    return refused(error);
  }
  redirect("/dashboard"); // opens another business, or setting one up
}

export async function createKey(_prev: ActionResult<{ secret: string }>, form: FormData): Promise<ActionResult<{ secret: string }>> {
  const name = text(form, "name");
  if (!name) return { ok: false, error: "Give the key a name, like Website or Mobile app." };
  try {
    const { secret } = await teamApi<{ secret: string }>(`${await organisationPath()}/api_keys`, {
      method: "POST",
      body: { merchant_id: text(form, "merchantId"), name },
    });
    revalidatePath("/dashboard/api-keys");
    return { ok: true, secret };
  } catch (error) {
    return refused(error);
  }
}

export async function replaceKey(_prev: ActionResult<{ secret: string }>, form: FormData): Promise<ActionResult<{ secret: string }>> {
  try {
    const { secret } = await teamApi<{ secret: string }>(`${await organisationPath()}/api_keys/${id(form, "keyId")}/roll`, {
      method: "POST",
      body: { merchant_id: text(form, "merchantId"), grace_seconds: text(form, "grace") },
    });
    revalidatePath("/dashboard/api-keys");
    return { ok: true, secret };
  } catch (error) {
    return refused(error);
  }
}

export async function revokeKey(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await teamApi(`${await organisationPath()}/api_keys/${id(form, "keyId")}?merchant_id=${id(form, "merchantId")}`, { method: "DELETE" });
    revalidatePath("/dashboard/api-keys");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function renameBusiness(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const name = text(form, "name");
  if (!name) return { ok: false, error: "Enter your business's name." };
  try {
    await teamApi(await organisationPath(), { method: "PATCH", body: { name } });
    revalidatePath("/dashboard", "layout");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function renameMe(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const name = text(form, "name");
  if (!name) return { ok: false, error: "Enter your name." };
  try {
    await teamApi("/app/profile", { method: "PATCH", body: { name } });
    revalidatePath("/dashboard", "layout");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function signOutDevice(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  try {
    await teamApi(`/app/sessions/${id(form, "deviceId")}`, { method: "DELETE" });
    revalidatePath("/dashboard/settings");
    return { ok: true };
  } catch (error) {
    return refused(error);
  }
}

export async function signOutEverywhere(): Promise<ActionResult> {
  try {
    await teamApi("/app/sessions/all", { method: "DELETE" });
  } catch (error) {
    return refused(error);
  }
  await clearSession();
  redirect("/sign-in");
}
