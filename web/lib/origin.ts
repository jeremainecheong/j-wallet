import "server-only";
import { headers } from "next/headers";

// The address people reach this site at, for links that leave it.
export async function siteOrigin(): Promise<string> {
  const head = await headers();
  const host = head.get("x-forwarded-host") ?? head.get("host") ?? "localhost:3000";
  return `${head.get("x-forwarded-proto") ?? "http"}://${host}`;
}
