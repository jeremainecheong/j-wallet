// Calls edge_api's help endpoints for a visitor who has no account to prove.
// This server proves itself with OPS_API_TOKEN, so edge_api believes the address it passes on.
import "server-only";
import { headers } from "next/headers";
import { clientIp } from "@/lib/clientIp";
import { edgeRequest } from "@/lib/edge";

export async function helpApi<T>(path: string, body: Record<string, unknown>): Promise<T> {
  return edgeRequest<T>(path, {
    method: "POST",
    body,
    headers: { authorization: `Bearer ${process.env.OPS_API_TOKEN ?? ""}`, "x-client-ip": clientIp((await headers()).get("x-forwarded-for")) },
  });
}
