// The buyer's session token, in an httpOnly cookie that only this server
// reads. edge_api issues and checks it; page scripts never see it, so a
// script that gets into a page cannot carry it away.
import "server-only";
import { cookies } from "next/headers";

export const BUYER_COOKIE = "jw_buyer_session";
// As long as edge_api accepts an ordinary token (BuyerToken::TTL). One that locks itself says how much longer.
const TTL_SECONDS = 12 * 60 * 60;

export async function buyerSession(): Promise<string | null> {
  return (await cookies()).get(BUYER_COOKIE)?.value ?? null;
}

export async function setBuyerSession(token: string, seconds = TTL_SECONDS): Promise<void> {
  (await cookies()).set(BUYER_COOKIE, token, {
    httpOnly: true,
    sameSite: "strict",
    secure: process.env.NODE_ENV === "production" && process.env.COOKIES_INSECURE !== "1",
    path: "/",
    maxAge: seconds,
  });
}

export async function clearBuyerSession(): Promise<void> {
  (await cookies()).delete(BUYER_COOKIE);
}
