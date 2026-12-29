// One request from this server to jwallet's API, with errors as ApiError.
import "server-only";
import { fetchPatiently } from "./patience";

export const edgeApiUrl = () => process.env.EDGE_API_URL ?? "http://localhost:3001";

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly code: string,
  ) {
    super(message);
    this.name = "ApiError";
  }
}

export type EdgeRequest = {
  method?: "GET" | "POST" | "PUT" | "PATCH" | "DELETE";
  body?: Record<string, unknown>;
  idempotencyKey?: string;
  headers?: Record<string, string>;
};

export async function edgeRequest<T>(path: string, { method = "GET", body, idempotencyKey, headers }: EdgeRequest = {}): Promise<T> {
  let response: Response;
  try {
    const init: RequestInit = {
      method,
      headers: {
        accept: "application/json",
        ...(body ? { "content-type": "application/json" } : {}),
        ...(idempotencyKey ? { "idempotency-key": idempotencyKey } : {}),
        ...headers,
      },
      body: body ? JSON.stringify(body) : undefined,
      cache: "no-store",
      signal: AbortSignal.timeout(10_000),
    };
    response = await fetchPatiently(`${edgeApiUrl()}${path}`, init, { repeatable: method === "GET" || idempotencyKey !== undefined });
  } catch {
    throw new ApiError("jwallet did not answer. It may or may not have taken effect; try again.", 503, "unreachable");
  }
  const payload = (await response.json().catch(() => null)) as { error?: { message?: string; code?: string } } | null;
  if (!response.ok) {
    throw new ApiError(sentence(payload?.error?.message) || `jwallet answered HTTP ${response.status}.`, response.status, payload?.error?.code ?? "http_error");
  }
  return payload as T;
}

// API messages are written for logs too: lower case, no full stop.
function sentence(message: string | undefined): string {
  const text = message?.trim() ?? "";
  if (!text) return "";
  return text.charAt(0).toUpperCase() + text.slice(1) + (/[.!?]$/.test(text) ? "" : ".");
}
