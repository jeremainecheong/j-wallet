// The operator's session token, in an httpOnly cookie that only this server
// reads. Core owns the session: it checks the token on every request, so
// ending it there works at once whatever the cookie says.
import "server-only";
import { cookies } from "next/headers";

export const OPS_COOKIE = "jw_ops_session";

export async function opsSession(): Promise<string | null> {
  return (await cookies()).get(OPS_COOKIE)?.value ?? null;
}

// expiresAt is in Unix seconds.
export async function setOpsSession(token: string, expiresAt: number): Promise<void> {
  (await cookies()).set(OPS_COOKIE, token, {
    httpOnly: true,
    sameSite: "strict",
    secure: process.env.NODE_ENV === "production" && process.env.COOKIES_INSECURE !== "1",
    path: "/",
    expires: new Date(expiresAt * 1000),
  });
}

export async function clearOpsSession(): Promise<void> {
  (await cookies()).delete(OPS_COOKIE);
}
