// Server-side client for the till's endpoints (edge_api /till), as the signed-in team member.
import "server-only";
import { redirect } from "next/navigation";
import { cache } from "react";
import type { PassesToday } from "@/lib/merchant/subscriptions";
import { ApiError, edgeRequest, type EdgeRequest } from "@/lib/edge";
import { isSameOrigin } from "@/lib/sameOrigin";
import { currentTeam, visitorHeaders } from "@/lib/team/api";
import { sessionToken } from "@/lib/team/session";
import { can, type Team } from "@/lib/team/team";
import { placeHeaders } from "./place";
import type { Till } from "./types";

// merchantId: what the till screen was opened for. Asking for it by name, not by whichever business the browser opened
// last, keeps a till on its own shop and saves looking the person up again on every status check.
export async function tillApi<T>(path: string, merchantId: string, options: EdgeRequest = {}): Promise<T> {
  const token = await sessionToken();
  if (!token) throw new ApiError("Sign in to continue.", 401, "session_missing");
  return edgeRequest<T>(`/till${path}`, {
    ...options,
    headers: { authorization: `Bearer ${token}`, "jwallet-merchant": merchantId, ...(await placeHeaders()), ...(await visitorHeaders()) },
  });
}

// What this till has and who is at it. The bar and the page under it ask once between them.
export const openTill = cache((merchantId: string) => tillApi<Till>("", merchantId));

// What customers used of their passes today, asked once for the bar and the page.
export const passesToday = cache((merchantId: string) => tillApi<PassesToday>("/passes", merchantId));

// The team of someone who may open the till.
export async function tillTeam(): Promise<Team> {
  const team = await currentTeam();
  if (!can(team, "till.sell") && !can(team, "business.view")) redirect("/dashboard");
  return team;
}

// Answers the till screen's own requests: { data } or { error: { code, message } }.
export async function answer(request: Request, work: (merchantId: string) => Promise<unknown>): Promise<Response> {
  const headers = { "cache-control": "no-store" };
  const merchantId = request.headers.get("x-till-shop") ?? "";
  if (!isSameOrigin(request.headers) || !/^[\w-]{1,64}$/.test(merchantId)) {
    return Response.json({ error: { code: "forbidden", message: "This request did not come from the till." } }, { status: 403, headers });
  }
  try {
    return Response.json({ data: await work(merchantId) }, { headers });
  } catch (error) {
    if (!(error instanceof ApiError)) throw error;
    return Response.json({ error: { code: error.code, message: error.message } }, { status: error.status, headers });
  }
}
