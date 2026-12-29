// Which till this device is, and who typed their PIN on it. Both are cookies only this server reads. The first grants
// nothing; the second is worth a sale in that person's name, and jwallet ends it by itself.
import "server-only";
import { cookies } from "next/headers";
import { cookieOptions, STAFF_COOKIE } from "@/lib/team/session";

const REGISTER = "jw_till";
const YEAR = 60 * 60 * 24 * 365;

export async function placeHeaders(): Promise<Record<string, string>> {
  const jar = await cookies();
  const register = jar.get(REGISTER)?.value;
  const staff = jar.get(STAFF_COOKIE)?.value;
  return { ...(register ? { "jwallet-till": register } : {}), ...(staff ? { "jwallet-staff": staff } : {}) };
}

async function keep(name: string, value: string | null, options: { maxAge?: number } = {}): Promise<void> {
  const jar = await cookies();
  if (value) jar.set(name, value, { ...cookieOptions(), ...options });
  else jar.delete(name);
}

export const setRegister = (id: string | null) => keep(REGISTER, id, { maxAge: YEAR });
export const setStaff = (token: string | null) => keep(STAFF_COOKIE, token);
