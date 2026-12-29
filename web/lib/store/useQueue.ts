"use client";

import { useCallback, useSyncExternalStore } from "react";
import { tillFetch } from "@/lib/till/browser";
import { chime, readySound } from "@/lib/till/chime";
import { arrived } from "./queue";
import type { Queue, QueueOrder } from "./types";

// One question for the whole till, however many places show the answer: the tab's count and the orders screen.
const EVERY_MS = 5000;
// A shop without a store is asked about seldom.
const NO_STORE_MS = 60_000;

// reached: whether the last question was answered. queue is null until the first answer.
export type QueueState = { queue: Queue | null; reached: boolean };
const NOTHING: QueueState = { queue: null, reached: true };

let shop = "";
let state = NOTHING;
let seen: Set<string> | null = null;
let timer: ReturnType<typeof setTimeout> | undefined;
let asking = false;
// Goes up with every change made here, so an answer from before it is not shown over it.
let edition = 0;
const listeners = new Set<() => void>();

function show(next: QueueState) {
  state = next;
  listeners.forEach((listener) => listener());
}

function hear({ orders }: Queue) {
  if (seen && arrived(seen, orders).length > 0) chime();
  seen = new Set(orders.map(({ id }) => id));
}

export async function refreshQueue(): Promise<void> {
  clearTimeout(timer);
  if (asking || !shop) return;
  asking = true;
  const [asked, before] = [shop, edition];
  try {
    const queue = await tillFetch<Queue>(asked, "/orders");
    if (asked === shop && before === edition) {
      hear(queue);
      show({ queue, reached: true });
    }
  } catch {
    if (asked === shop) show({ ...state, reached: false });
  } finally {
    asking = false;
    if (listeners.size) timer = setTimeout(refreshQueue, state.queue && !state.queue.store?.published && state.queue.orders.length === 0 ? NO_STORE_MS : EVERY_MS);
  }
}

// Shows a change at once; the next answer confirms it.
export function changeQueue(change: (queue: Queue) => Queue) {
  edition++;
  if (state.queue) show({ ...state, queue: change(state.queue) });
}
export const replaceOrder = (order: QueueOrder) =>
  changeQueue((queue) => ({ ...queue, orders: queue.orders.flatMap((one) => (one.id !== order.id ? [one] : order.closed ? [] : [order])) }));

function subscribe(of: string, listener: () => void) {
  if (of !== shop) {
    shop = of;
    seen = null;
    state = NOTHING;
  }
  listeners.add(listener);
  if (listeners.size === 1) {
    void refreshQueue();
    // Sound needs one touch of the page first.
    window.addEventListener("pointerdown", readySound, { once: true });
    document.addEventListener("visibilitychange", onLook);
  }
  return () => {
    listeners.delete(listener);
    if (listeners.size) return;
    clearTimeout(timer);
    document.removeEventListener("visibilitychange", onLook);
    window.removeEventListener("pointerdown", readySound);
  };
}
const onLook = () => document.visibilityState === "visible" && void refreshQueue();

// first is what the server already read for the orders screen.
export function useQueue(of: string, first?: Queue): QueueState {
  const known = first ? firstState(first) : NOTHING;
  return useSyncExternalStore(
    useCallback((listener: () => void) => subscribe(of, listener), [of]),
    () => (of === shop && state.queue ? state : known),
    () => known,
  );
}

const firstStates = new WeakMap<Queue, QueueState>();
function firstState(queue: Queue): QueueState {
  let known = firstStates.get(queue);
  if (!known) firstStates.set(queue, (known = { queue, reached: true }));
  return known;
}

export const useNewOrders = (of: string) => useQueue(of).queue?.orders.filter((order) => order.state === "new").length ?? 0;
