// Calls edge_api's buyer GraphQL for a browser. This server proves itself
// with OPS_API_TOKEN, so edge_api believes the browser address it passes on
// and hands new sessions back in a header instead of the answer.
import "server-only";
import { headers } from "next/headers";
import { clientIp } from "@/lib/clientIp";
import { fetchPatiently } from "@/lib/patience";

export class BuyerApiNotConfigured extends Error {}

export async function buyerApi(body: string, { session, headers, device }: { session: string | null; headers: Headers; device?: string }): Promise<Response> {
  const token = process.env.OPS_API_TOKEN;
  if (!token) throw new BuyerApiNotConfigured("OPS_API_TOKEN is not set for the web server.");
  const init: RequestInit = {
    method: "POST",
    headers: {
      "content-type": "application/json",
      accept: "application/graphql-response+json, application/json",
      "x-web-token": token,
      "x-client-ip": clientIp(headers.get("x-forwarded-for")),
      // Kept with a bank mandate, and names the device a passkey was made on.
      "user-agent": headers.get("user-agent") ?? "",
      ...(device ? { "x-client-device": device } : {}),
      ...(session ? { authorization: `Bearer ${session}` } : {}),
    },
    body,
    cache: "no-store",
    signal: AbortSignal.timeout(30_000),
  };
  return fetchPatiently(new URL("/graphql", process.env.EDGE_API_URL ?? "http://localhost:3001"), init, { repeatable: harmlessTwice(body) });
}

// A query, or a mutation that carries an idempotency key. Not a sign-in code, which would go out twice.
export function harmlessTwice(body: string): boolean {
  try {
    const { query, variables } = JSON.parse(body) as { query?: unknown; variables?: { input?: { idempotencyKey?: unknown } } };
    if (typeof query !== "string") return false;
    return /^\s*(query\b|\{)/.test(query) || typeof variables?.input?.idempotencyKey === "string";
  } catch {
    return false;
  }
}

// Something anyone with the address may see, read while the page is made. No session is sent.
export async function publicRead<T>(query: string, variables: Record<string, unknown>): Promise<T> {
  const answer = await buyerApi(JSON.stringify({ query, variables }), { session: null, headers: await headers() });
  const { data, errors } = (await answer.json()) as { data?: T; errors?: { message: string }[] };
  if (!data || errors?.length) throw new Error(errors?.[0]?.message ?? `jwallet answered ${answer.status}.`);
  return data;
}
