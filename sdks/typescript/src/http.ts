import { randomUUID } from "node:crypto";
import { apiError, ConnectionError, JWalletError } from "./errors.ts";
import type { ApiError } from "./types.ts";

export interface ClientOptions {
  /** Your secret key. Defaults to the JWALLET_API_KEY environment variable. */
  apiKey?: string;
  /** Defaults to JWALLET_BASE_URL, then the local sandbox. */
  baseUrl?: string;
  /** The API version to answer in. Defaults to the one this library was written for. */
  apiVersion?: string;
  /** Retries after a lost connection, a 429 or a 5xx. Default 2. */
  maxRetries?: number;
  /** Per attempt, in milliseconds. Default 30000. */
  timeout?: number;
  fetch?: typeof fetch;
}

export interface RequestOptions {
  /**
   * Makes a POST safe to repeat. One is made for you and reused across automatic retries; pass your own, such as your
   * order number, so that a retry after your process restarts is safe as well.
   */
  idempotencyKey?: string;
  signal?: AbortSignal;
}

type Query = object;

export const API_VERSION = "2026-12-06";
export const LIBRARY_VERSION = "0.1.0";
const MAX_DELAY_MS = 8_000;

export class HttpClient {
  readonly #apiKey: string;
  readonly #baseUrl: string;
  readonly #apiVersion: string;
  readonly #maxRetries: number;
  readonly #timeout: number;
  readonly #fetch: typeof fetch;

  constructor(options: ClientOptions) {
    const apiKey = options.apiKey ?? process.env.JWALLET_API_KEY;
    if (!apiKey) throw new JWalletError("No API key. Pass apiKey or set JWALLET_API_KEY.");
    this.#apiKey = apiKey;
    this.#baseUrl = (options.baseUrl ?? process.env.JWALLET_BASE_URL ?? "http://localhost:3001").replace(/\/+$/, "");
    this.#apiVersion = options.apiVersion ?? API_VERSION;
    this.#maxRetries = options.maxRetries ?? 2;
    this.#timeout = options.timeout ?? 30_000;
    this.#fetch = options.fetch ?? fetch;
  }

  get<T>(path: string, query: Query = {}, options: RequestOptions = {}): Promise<T> {
    const search = new URLSearchParams();
    for (const [name, value] of Object.entries(query)) if (value !== undefined) search.set(name, String(value));
    return this.#request<T>("GET", search.size ? `${path}?${search}` : path, undefined, options);
  }

  post<T>(path: string, body: object = {}, options: RequestOptions = {}): Promise<T> {
    return this.#request<T>("POST", path, JSON.stringify(body), { idempotencyKey: randomUUID(), ...stripUndefined(options) });
  }

  async #request<T>(method: string, path: string, body: string | undefined, options: RequestOptions): Promise<T> {
    const headers: Record<string, string> = {
      accept: "application/json",
      authorization: `Bearer ${this.#apiKey}`,
      "jwallet-version": this.#apiVersion,
      "user-agent": `jwallet-node/${LIBRARY_VERSION}`,
    };
    if (body !== undefined) headers["content-type"] = "application/json";
    if (options.idempotencyKey) headers["idempotency-key"] = options.idempotencyKey;

    for (let attempt = 0; ; attempt++) {
      const last = attempt >= this.#maxRetries;
      let response: Response;
      let text: string;
      try {
        const timeout = AbortSignal.timeout(this.#timeout);
        const signal = options.signal ? AbortSignal.any([options.signal, timeout]) : timeout;
        response = await this.#fetch(this.#baseUrl + path, { method, headers, body, signal, redirect: "error" });
        text = await response.text();
      } catch (cause) {
        options.signal?.throwIfAborted();
        if (last) throw new ConnectionError(`No answer from J-Wallet at ${this.#baseUrl}`, options.idempotencyKey, { cause });
        await pause(delay(attempt), options.signal);
        continue;
      }
      const parsed = parse(text);
      if (response.ok && parsed) return parsed as T;

      const error = (parsed?.error ?? {}) as Partial<ApiError>;
      if (last || !retryable(response.status, error.code)) {
        throw apiError(response.status, error, response.headers.get("x-request-id") ?? undefined);
      }
      await pause(delay(attempt, response.headers.get("retry-after")), options.signal);
    }
  }
}

function retryable(status: number, code: string | undefined): boolean {
  return status === 429 || status >= 500 || (status === 409 && code === "contention");
}

/** Half a second, doubling, with jitter; Retry-After when the server asks for longer. */
function delay(attempt: number, retryAfter?: string | null): number {
  const backoff = Math.min(500 * 2 ** attempt, MAX_DELAY_MS) * (0.5 + Math.random() / 2);
  return Math.max(backoff, Math.min(Number(retryAfter) * 1000 || 0, MAX_DELAY_MS));
}

function pause(ms: number, signal?: AbortSignal): Promise<void> {
  return new Promise((resolve, reject) => {
    const abort = () => {
      clearTimeout(timer);
      reject(signal?.reason);
    };
    const timer = setTimeout(() => {
      signal?.removeEventListener("abort", abort);
      resolve();
    }, ms);
    signal?.addEventListener("abort", abort, { once: true });
  });
}

function parse(text: string): Record<string, unknown> | null {
  try {
    const value: unknown = JSON.parse(text);
    return typeof value === "object" && value !== null ? (value as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

function stripUndefined<T extends object>(value: T): T {
  return Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined)) as T;
}

/** Follows a list page by page. cursor picks what the next page starts after. */
export async function* pages<T>(
  fetchPage: (startingAfter?: string) => Promise<{ data: T[]; has_more: boolean }>,
  cursor: (item: T) => string,
): AsyncGenerator<T, void, undefined> {
  let after: string | undefined;
  for (;;) {
    const page = await fetchPage(after);
    yield* page.data;
    const last = page.data.at(-1);
    if (!page.has_more || last === undefined) return;
    after = cursor(last);
  }
}
