import type { Money } from "@/lib/money";
import { locksHere } from "./lock";
import { isInstalled } from "./platform";

// The balance this phone saw last, so the app opens with a figure while the real one is on its way. It is only kept by
// the app on a home screen, which is somebody's own phone: a browser tab may be on a shared computer. It is the one
// private thing kept, tied to one sign-in, and goes with it. A wallet that locks itself keeps none: it would show before
// the lock is opened.
const KEY = "jwallet.lastBalance";
const KEEP_FOR_MS = 30 * 24 * 60 * 60 * 1000;

// shops: their rewards sit above the balance, so the opening page can leave room for them.
export type LastBalance = { available: Money; at: number; shops?: true };

export function rememberBalance(available: Money, mark: string | null, now = Date.now(), shops = false): void {
  if (!mark || !isInstalled() || locksHere()) return;
  try {
    window.localStorage.setItem(KEY, JSON.stringify({ mark, available, at: now, ...(shops && { shops }) }));
  } catch {
    // Storage is full or switched off: the app opens without it.
  }
}

export function lastBalance(mark: string | null, now = Date.now()): LastBalance | null {
  try {
    const kept = JSON.parse(window.localStorage.getItem(KEY) ?? "null");
    if (!kept) return null;
    if (kept.mark !== mark || !isInstalled() || locksHere() || !(now - kept.at < KEEP_FOR_MS) || !/^-?\d+$/.test(kept.available.amountMinor)) {
      forgetBalance();
      return null;
    }
    return { available: { amountMinor: kept.available.amountMinor, currency: String(kept.available.currency) }, at: kept.at, ...(kept.shops === true && { shops: true }) };
  } catch {
    return null;
  }
}

export function forgetBalance(): void {
  window.localStorage.removeItem(KEY);
}

// "3:40 PM" today, else "December 28, 3:40 PM".
export function asOf(at: number, now = Date.now()): string {
  const time = new Date(at).toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" });
  if (new Date(at).toDateString() === new Date(now).toDateString()) return time;
  return `${new Date(at).toLocaleDateString(undefined, { month: "long", day: "numeric" })}, ${time}`;
}
