"use server";

import { redirect } from "next/navigation";
import { OpsApiError, opsFetch } from "@/lib/ops/client";
import { clearOpsSession, opsSession, setOpsSession } from "@/lib/ops/session";

export type OperatorSignInState = { error: string } | null;

export async function signInOperator(_prev: OperatorSignInState, form: FormData): Promise<OperatorSignInState> {
  const field = (name: string) => String(form.get(name) ?? "");
  const code = field("code").replace(/\s/g, "");
  let session: { token: string; expires_at: number };
  try {
    const response = await opsFetch("/ops/session", {
      method: "POST",
      body: { email: field("email").trim(), password: field("password"), code },
    });
    const body = await response.json().catch(() => null);
    if (!response.ok) return { error: body?.error?.message ?? "We could not sign you in. Try again." };
    session = body;
  } catch (error) {
    if (!(error instanceof OpsApiError)) console.error(error);
    return { error: "We could not sign you in. Try again." };
  }
  await setOpsSession(session.token, session.expires_at);
  redirect("/recon");
}

export async function signOutOperator(): Promise<void> {
  const session = await opsSession();
  if (session) {
    try {
      await opsFetch("/ops/session", { method: "DELETE", session });
    } catch (error) {
      // The cookie goes either way; the session idles out in core.
      console.error(error);
    }
  }
  await clearOpsSession();
  redirect("/ops/sign-in");
}
