// Server-side client for the dashboard's own endpoints (edge_api /app).
import "server-only";
import { cache } from "react";
import { headers } from "next/headers";
import { redirect, unstable_rethrow } from "next/navigation";
import { clientIp } from "@/lib/clientIp";
import { ApiError, edgeRequest, type EdgeRequest } from "@/lib/edge";
import { openMerchantId, sessionToken } from "./session";
import { pickTeam, type Team } from "./team";
import type { Profile } from "./types";

// token: for the call right after signing in, before the cookie is readable.
export async function teamApi<T>(path: string, { token, ...init }: EdgeRequest & { token?: string } = {}): Promise<T> {
  const bearer = token ?? (await sessionToken());
  if (!bearer) throw new ApiError("Sign in to continue.", 401, "session_missing");
  return edgeRequest<T>(path, { ...init, headers: { authorization: `Bearer ${bearer}` } });
}

// Sign-in calls have no session yet. They pass on who is asking, for rate
// limits and the list of signed-in devices; edge_api believes the address
// because this server proves itself with OPS_API_TOKEN.
export async function publicApi<T>(path: string, body: Record<string, unknown>): Promise<T> {
  const incoming = await headers();
  return edgeRequest<T>(path, {
    method: "POST",
    body,
    headers: { "user-agent": incoming.get("user-agent") ?? "", ...(await visitorHeaders()) },
  });
}

// Whose request this is, for limits per visitor.
export async function visitorHeaders(): Promise<Record<string, string>> {
  return { "x-web-token": process.env.OPS_API_TOKEN ?? "", "x-client-ip": clientIp((await headers()).get("x-forwarded-for")) };
}

// The signed-in person, or null. Asked once per page however many parts need it.
export const currentProfile = cache(async (): Promise<Profile | null> => {
  if (!(await sessionToken())) return null;
  try {
    return await teamApi<Profile>("/app/profile");
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) return null;
    throw error;
  }
});

// The business being viewed. Sends people without a session to sign in, and
// people without a business to set one up.
export async function currentTeam(): Promise<Team> {
  const profile = await currentProfile();
  if (!profile) redirect((await sessionToken()) ? "/sign-in?ended=1" : "/sign-in");
  const team = pickTeam(profile, await openMerchantId());
  if (!team) redirect("/welcome");
  return team;
}

// For parts of a page that should disappear, not break it, when jwallet does
// not answer: the page's own content reports the problem.
export async function currentTeamOrNull(): Promise<Team | null> {
  try {
    return await currentTeam();
  } catch (error) {
    unstable_rethrow(error);
    return null;
  }
}
