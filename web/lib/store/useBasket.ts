"use client";

import { useCallback, useSyncExternalStore } from "react";
import { readSaved, type Cart } from "@/lib/till/cart";
import { store, stored } from "@/lib/till/store";
import { readPlaced, withPlaced, type Placed } from "./basket";

// Kept in this browser, one basket for each shop, so a reload or a visit tomorrow finds it again.
const basketName = (slug: string) => `jwallet.basket.${slug}`;
const PLACED = "jwallet.placed";
const listeners = new Set<() => void>();
const cache = new Map<string, { text: string | null; value: unknown }>();

function read<T>(name: string, parse: (text: string | null) => T): T {
  const text = stored(name);
  const known = cache.get(name);
  if (known && known.text === text) return known.value as T;
  const value = parse(text);
  cache.set(name, { text, value });
  return value;
}

function write(name: string, value: unknown) {
  store(name, JSON.stringify(value));
  listeners.forEach((listener) => listener());
}

const subscribe = (listener: () => void) => {
  listeners.add(listener);
  // The same shop open in another tab.
  window.addEventListener("storage", listener);
  return () => {
    listeners.delete(listener);
    window.removeEventListener("storage", listener);
  };
};

const EMPTY: Cart = [];
const NONE: Placed[] = [];
const readCart = (text: string | null) => readSaved(text).cart;

// ready is false until the browser has looked, so a page never says "empty" by mistake.
export function useBasket(slug: string): { cart: Cart; ready: boolean; setCart: (cart: Cart) => void } {
  const name = basketName(slug);
  const cart = useSyncExternalStore(subscribe, () => read(name, readCart), () => EMPTY);
  const ready = useSyncExternalStore(subscribe, () => true, () => false);
  return { cart, ready, setCart: useCallback((next: Cart) => write(name, { cart: next }), [name]) };
}

export const usePlaced = () => useSyncExternalStore(subscribe, () => read(PLACED, readPlaced), () => NONE);
export const rememberPlaced = (one: Placed) => write(PLACED, withPlaced(read(PLACED, readPlaced), one));

// What this browser remembers once the order moved on. Paying empties the basket, once: the next visit starts a new one.
// over: nothing more to wait for, so the shop's page stops pointing at it.
export function notePlaced(code: string, { paid, over }: { paid: boolean; over: boolean }) {
  const all = read(PLACED, readPlaced);
  const known = all.find((one) => one.code === code);
  if (!known || (!!known.paid === paid && !!known.over === over)) return;
  if (paid && !known.paid) write(basketName(known.slug), { cart: [] });
  write(PLACED, all.map((one) => (one === known ? { ...one, paid: paid || !!one.paid, over } : one)));
}
