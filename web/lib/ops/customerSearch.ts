// The console's search for a customer, for the search page and the quick menu.
// It lives outside both, so coming back from a customer finds the results as
// they were. What was typed is somebody's name or address: it travels in the
// body of a request and is kept in this tab's memory, never in an address.
"use client";

import { useSyncExternalStore } from "react";
import type { CustomerSearchResult } from "./customers";

export type SearchState = { text: string; busy: boolean; result: CustomerSearchResult | null; error: string | null; signedOut: boolean };

const IDLE: SearchState = { text: "", busy: false, result: null, error: null, signedOut: false };
let state = IDLE;
let latest: AbortController | null = null;
const listeners = new Set<() => void>();

function set(next: SearchState) {
  state = next;
  listeners.forEach((listener) => listener());
}

export async function findCustomers(typed: string): Promise<void> {
  const text = typed.trim();
  latest?.abort();
  if (!text) return set(IDLE);
  const mine = (latest = new AbortController());
  // The last answer stays up while the next one is on its way.
  set({ ...state, text, busy: true, error: null });
  let answer: Partial<SearchState>;
  try {
    const response = await fetch("/ops/customers", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ text }),
      signal: mine.signal,
    });
    const body = await response.json();
    answer = response.ok ? { result: body } : { error: body.error.message, signedOut: response.status === 401 };
  } catch {
    answer = { error: "We could not search just now. Try again." };
  }
  if (latest === mine) set({ ...IDLE, text, ...answer });
}

export function forgetSearch() {
  latest?.abort();
  latest = null;
  set(IDLE);
}

const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => listeners.delete(listener);
};

export const useCustomerSearch = () => useSyncExternalStore(subscribe, () => state, () => IDLE);
