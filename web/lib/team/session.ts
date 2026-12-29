// The dashboard's two cookies. jw_session holds the session token, which only
// this server reads. Core owns the session, so ending it there works within
// seconds whatever the cookie says. jw_merchant remembers which business was
// open and grants nothing.
//
// Both are SameSite=Lax, not Strict: people come back here from Stripe and
// from links in email, and Strict would show them as signed out. Nothing
// changes on a GET, and Next.js refuses server actions from other origins.
import "server-only";
import { cookies } from "next/headers";

export const SESSION_COOKIE = "jw_session";
export const MERCHANT_COOKIE = "jw_merchant";
// Who typed their PIN on this till (lib/till/place.ts).
export const STAFF_COOKIE = "jw_staff";

export const cookieOptions = () => ({
  httpOnly: true,
  sameSite: "lax" as const,
  secure: process.env.NODE_ENV === "production" && process.env.COOKIES_INSECURE !== "1",
  path: "/",
});

export async function sessionToken(): Promise<string | null> {
  return (await cookies()).get(SESSION_COOKIE)?.value ?? null;
}

// expiresAt is in Unix seconds.
export async function setSession(token: string, expiresAt: number): Promise<void> {
  (await cookies()).set(SESSION_COOKIE, token, { ...cookieOptions(), expires: new Date(expiresAt * 1000) });
}

export async function openMerchantId(): Promise<string | null> {
  return (await cookies()).get(MERCHANT_COOKIE)?.value ?? null;
}

export async function setOpenMerchant(merchantId: string): Promise<void> {
  (await cookies()).set(MERCHANT_COOKIE, merchantId, { ...cookieOptions(), maxAge: 60 * 60 * 24 * 365 });
}

export async function clearSession(): Promise<void> {
  const jar = await cookies();
  jar.delete(SESSION_COOKIE);
  jar.delete(MERCHANT_COOKIE);
  jar.delete(STAFF_COOKIE);
}
