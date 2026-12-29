"use server";

import { redirect } from "next/navigation";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { publicApi, teamApi } from "@/lib/team/api";
import { clearSession, openMerchantId, setOpenMerchant, setSession } from "@/lib/team/session";
import { can, pickTeam, safeNext } from "@/lib/team/team";
import type { Organisation, Profile } from "@/lib/team/types";

export type StartedSignIn = { signInId: string; devCode: string | null };

export async function startSignIn(email: string): Promise<NonNullable<ActionResult<StartedSignIn>>> {
  try {
    const started = await publicApi<{ sign_in_id: string; dev_code: string | null }>("/app/sign_in", { email: String(email) });
    return { ok: true, signInId: started.sign_in_id, devCode: started.dev_code };
  } catch (error) {
    return failure(error);
  }
}

// Signs in and moves on. inviteId joins that team at once, because the code
// has just proved the person owns the invited address.
export async function finishSignIn(input: {
  signInId: string;
  code: string;
  inviteId?: string;
  next?: string | null;
}): Promise<NonNullable<ActionResult>> {
  let destination: string;
  try {
    const session = await publicApi<{ token: string; expires_at: number }>("/app/sign_in/verify", {
      sign_in_id: String(input.signInId),
      code: String(input.code),
    });
    await setSession(session.token, session.expires_at);
    destination = input.inviteId ? await join(input.inviteId, session.token) : await landing(session.token, input.next);
  } catch (error) {
    return failure(error);
  }
  redirect(destination);
}

async function landing(token: string, next: string | null | undefined): Promise<string> {
  const profile = await teamApi<Profile>("/app/profile", { token });
  const team = pickTeam(profile, await openMerchantId());
  if (!team) return "/welcome";
  await setOpenMerchant(team.merchantId);
  return can(team, "business.view") ? safeNext(next) : "/till";
}

async function join(inviteId: string, token?: string): Promise<string> {
  const joined = await teamApi<Organisation>(`/app/invites/${encodeURIComponent(inviteId)}/accept`, { method: "POST", token });
  if (joined.test_merchant) await setOpenMerchant(joined.test_merchant);
  const { user } = await teamApi<Profile>("/app/profile", { token });
  if (!user.name) return "/welcome";
  return joined.permissions.includes("business.view") ? "/dashboard" : "/till";
}

export async function acceptInvite(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  let destination: string;
  try {
    destination = await join(text(form, "inviteId"));
  } catch (error) {
    return failure(error);
  }
  redirect(destination);
}

// The last step of signing up: who you are and what your business is called.
// Someone who joined a team only gives their name.
export async function setUp(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const name = text(form, "name");
  const business = text(form, "business");
  if (form.has("name") && !name) return { ok: false, error: "Enter your name." };
  if (form.has("business") && !business) return { ok: false, error: "Enter your business's name." };
  try {
    if (name) await teamApi("/app/profile", { method: "PATCH", body: { name } });
    if (business) {
      const created = await teamApi<Organisation>("/app/organisations", {
        method: "POST",
        idempotencyKey: text(form, "idempotencyKey"),
        body: { name: business },
      });
      if (created.test_merchant) await setOpenMerchant(created.test_merchant);
    }
  } catch (error) {
    return failure(error);
  }
  redirect("/dashboard");
}

export async function signOut(): Promise<void> {
  try {
    await teamApi("/app/session", { method: "DELETE" });
  } catch (error) {
    // The cookie goes either way; the session idles out in core.
    console.error(error);
  }
  await clearSession();
  redirect("/sign-in");
}
