// Server-side client for the ops API (served by edge_api under /ops): read-only
// GraphQL, and the customer endpoints, where staff can also stop something. Only server code calls it. Every request carries two credentials:
// this server's own token (OPS_API_TOKEN) and the signed-in operator's
// session. Neither reaches browser JavaScript.
import "server-only";
import { headers } from "next/headers";
import { unstable_rethrow } from "next/navigation";
import { clientIp } from "@/lib/clientIp";
import { opsSession } from "./session";

export class OpsApiError extends Error {}

// No session, or one that has ended. Pages send the operator to sign in.
export class OpsSignInRequired extends OpsApiError {
  constructor() {
    super("Sign in to continue.");
  }
}

type GraphQLResponse<T> = { data?: T; errors?: { message: string }[] };

export async function opsFetch(path: string, init: { method: string; body?: unknown; session?: string }): Promise<Response> {
  const url = process.env.OPS_API_URL;
  const token = process.env.OPS_API_TOKEN;
  if (!url || !token) {
    throw new OpsApiError("OPS_API_URL and OPS_API_TOKEN are not set for the web server.");
  }
  const forwardedFor = (await headers()).get("x-forwarded-for");
  try {
    return await fetch(new URL(path, url), {
      method: init.method,
      headers: {
        authorization: `Bearer ${token}`,
        "x-client-ip": clientIp(forwardedFor),
        ...(init.session ? { "x-ops-session": init.session } : {}),
        ...(init.body ? { "content-type": "application/json" } : {}),
      },
      body: init.body ? JSON.stringify(init.body) : undefined,
      cache: "no-store",
      signal: AbortSignal.timeout(10_000),
    });
  } catch (error) {
    // A page that was only being prepared, and no longer needs the answer, is no fault.
    unstable_rethrow(error);
    console.error("ops API unreachable:", error);
    throw new OpsApiError("The ops API did not answer. Try again.");
  }
}

export async function opsQuery<T>(query: string, variables: Record<string, unknown> = {}): Promise<T> {
  const session = await opsSession();
  if (!session) throw new OpsSignInRequired();

  const response = await opsFetch("/ops/graphql", { method: "POST", body: { query, variables }, session });
  if (response.status === 401) throw new OpsSignInRequired();
  if (!response.ok) throw new OpsApiError(`The ops API answered HTTP ${response.status}.`);

  const body = (await response.json()) as GraphQLResponse<T>;
  if (body.errors?.length) throw new OpsApiError(body.errors.map((e) => e.message).join("; "));
  if (!body.data) throw new OpsApiError("The ops API returned no data.");
  return body.data;
}

// A refusal worth showing: what the API said, and its code.
export class OpsRefusal extends OpsApiError {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export async function opsRest<T>(path: string, init: { method: string; body?: unknown } = { method: "GET" }): Promise<T> {
  const session = await opsSession();
  if (!session) throw new OpsSignInRequired();

  const response = await opsFetch(path, { ...init, session });
  if (response.ok) return (await response.json()) as T;
  const error = (await response.json().catch(() => null))?.error;
  if (response.status === 401) throw new OpsSignInRequired();
  throw new OpsRefusal(response.status, error?.code ?? "UNKNOWN", error?.message ?? "The ops API did not answer. Try again.");
}
