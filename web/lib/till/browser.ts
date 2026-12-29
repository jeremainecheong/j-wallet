"use client";

// What the till screen asks this server for.
export class TillError extends Error {
  constructor(
    message: string,
    readonly code: string,
    // No answer: the request may or may not have arrived. Sending it again with the same key is safe.
    readonly unreachable = false,
  ) {
    super(message);
  }
}

// A till that waits is worse than one that asks again.
const TIMEOUT_MS = 5000;

// The till no longer knows who or where it is, so the page has to ask.
export const PLACE_CHANGED = "till:place";
const ASK_AGAIN = ["till_not_chosen", "till_staff_needed"];

export async function tillFetch<T>(shop: string, path: string, init: { method?: "POST"; body?: unknown; key?: string; signal?: AbortSignal } = {}): Promise<T> {
  let response: Response;
  let payload: { data?: T; error?: { code: string; message: string } };
  try {
    const timeout = AbortSignal.timeout(TIMEOUT_MS);
    response = await fetch(`/till/api${path}`, {
      method: init.method ?? "GET",
      headers: { "x-till-shop": shop, ...(init.key ? { "idempotency-key": init.key } : {}), ...(init.body ? { "content-type": "application/json" } : {}) },
      body: init.body ? JSON.stringify(init.body) : undefined,
      cache: "no-store",
      signal: init.signal ? AbortSignal.any([init.signal, timeout]) : timeout,
    });
    payload = await response.json();
  } catch {
    throw new TillError("The till cannot reach jwallet.", "unreachable", true);
  }
  if (response.ok && payload.data !== undefined) return payload.data;
  if (payload.error && ASK_AGAIN.includes(payload.error.code)) window.dispatchEvent(new Event(PLACE_CHANGED));
  throw new TillError(payload.error?.message ?? "Something went wrong.", payload.error?.code ?? "unknown", response.status >= 500);
}

export const savedName = (shop: string) => `jwallet.till.${shop}`;
