import type { Checkpoint } from "./proof";

// The record as edge_api's GET /books gives it.
export type BooksRecord = {
  origin: string;
  size: number;
  checkpoint: string;
  public_key: string;
  opened_at: string;
  sealed_at: string;
  ended: { origin: string; reason: string; ended_at: string }[];
  publications: { place: string; size: number; reference: string; published_at: string }[];
};

const KEY = "jwallet.books.seen";

// The newest record this device has checked. It lives here and not with us, so that we cannot change what it saw.
export function lastSeen(): Checkpoint | null {
  try {
    const seen = JSON.parse(window.localStorage.getItem(KEY) ?? "null") as Checkpoint | null;
    return seen && typeof seen.origin === "string" && Number.isSafeInteger(seen.size) && seen.root && seen.key ? seen : null;
  } catch {
    return null;
  }
}

// Only for a checkpoint that passed. The larger one stays: it vouches for everything the smaller one did.
export function saw(now: Checkpoint): void {
  const before = lastSeen();
  if (before && before.origin === now.origin && before.size >= now.size) return;
  try {
    window.localStorage.setItem(KEY, JSON.stringify(now));
  } catch {
    // A full or closed storage: this device then remembers nothing, and the next look is a first look again.
  }
}

async function ask<T>(path: string): Promise<T> {
  const response = await fetch(path, { credentials: "omit", signal: AbortSignal.timeout(15_000) });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  return (await response.json()) as T;
}

export const fetchRecord = () => ask<BooksRecord>("/books/record");
export const fetchGrowth = (origin: string, earlier: number, size: number) =>
  ask<{ path: string[] }>(`/books/proof?${new URLSearchParams({ origin, earlier: String(earlier), size: String(size) })}`).then(({ path }) => path);
