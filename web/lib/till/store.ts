"use client";

import { useCallback, useSyncExternalStore } from "react";
import { savedName } from "./browser";
import { readSaved, type Saved } from "./cart";

// The sale in progress, kept in this browser so a reload or a crash finds it again.
const EMPTY: Saved = { cart: [], sale: null };
const shops = new Map<string, Saved>();
const listeners = new Set<() => void>();

function read(shop: string): Saved {
  let saved = shops.get(shop);
  if (!saved) shops.set(shop, (saved = readSaved(stored(savedName(shop)))));
  return saved;
}

// Private windows may refuse storage; the till then simply starts empty after a reload.
export function stored(name: string): string | null {
  try {
    return localStorage.getItem(name);
  } catch {
    return null;
  }
}

export function store(name: string, value: string): void {
  try {
    localStorage.setItem(name, value);
  } catch {
    // Nothing to do: it still works until the page is closed.
  }
}

const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => void listeners.delete(listener);
};

export function useSaved(shop: string): [Saved, (change: (now: Saved) => Partial<Saved>) => void] {
  const saved = useSyncExternalStore(
    subscribe,
    () => read(shop),
    () => EMPTY,
  );
  const save = useCallback(
    (change: (now: Saved) => Partial<Saved>) => {
      const now = read(shop);
      const next = { ...now, ...change(now) };
      shops.set(shop, next);
      store(savedName(shop), JSON.stringify(next));
      listeners.forEach((listener) => listener());
    },
    [shop],
  );
  return [saved, save];
}

const onNetwork = (listener: () => void) => {
  window.addEventListener("online", listener);
  window.addEventListener("offline", listener);
  return () => {
    window.removeEventListener("online", listener);
    window.removeEventListener("offline", listener);
  };
};

export const useOnline = () =>
  useSyncExternalStore(
    onNetwork,
    () => navigator.onLine,
    () => true,
  );
