// A random id for this browser, so that jwallet notices when an account is
// used from somewhere new. It names nobody, page scripts cannot read it, and
// signing out leaves it: the browser is still the same one.
import "server-only";
import { randomUUID } from "node:crypto";
import { cookies } from "next/headers";

const DEVICE_COOKIE = "jw_device";
const TWO_YEARS = 2 * 365 * 24 * 60 * 60;

export async function deviceId(): Promise<string> {
  const jar = await cookies();
  const known = jar.get(DEVICE_COOKIE)?.value;
  if (known && /^[\w-]{16,64}$/.test(known)) return known;
  const id = randomUUID();
  jar.set(DEVICE_COOKIE, id, {
    httpOnly: true,
    sameSite: "lax",
    secure: process.env.NODE_ENV === "production" && process.env.COOKIES_INSECURE !== "1",
    path: "/",
    maxAge: TWO_YEARS,
  });
  return id;
}
