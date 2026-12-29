// Calls edge_api's buyer GraphQL for a browser. This server proves itself
// with OPS_API_TOKEN, so edge_api believes the browser address it passes on
// and hands new sessions back in a header instead of the answer.
import "server-only";
import { clientIp } from "@/lib/clientIp";

export class BuyerApiNotConfigured extends Error {}

export async function buyerApi(body: string, { session, forwardedFor }: { session: string | null; forwardedFor: string | null }): Promise<Response> {
  const token = process.env.OPS_API_TOKEN;
  if (!token) throw new BuyerApiNotConfigured("OPS_API_TOKEN is not set for the web server.");
  return fetch(new URL("/graphql", process.env.EDGE_API_URL ?? "http://localhost:3001"), {
    method: "POST",
    headers: {
      "content-type": "application/json",
      accept: "application/graphql-response+json, application/json",
      "x-web-token": token,
      "x-client-ip": clientIp(forwardedFor),
      ...(session ? { authorization: `Bearer ${session}` } : {}),
    },
    body,
    cache: "no-store",
    signal: AbortSignal.timeout(30_000),
  });
}
