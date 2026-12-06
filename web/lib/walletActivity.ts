// What this browser did with a buyer's wallet, newest first. Core has no
// wallet history API yet, so this is a local convenience, not a statement.
import type { Money } from "./money";

export type Activity = {
  id: string;
  kind: "funded" | "sent" | "paid" | "topup";
  amount: Money;
  at: string;
  counterparty?: string;
};

const LIMIT = 20;
const key = (buyerId: string) => `jwallet.activity.${buyerId}`;

export function readActivity(buyerId: string): Activity[] {
  if (typeof window === "undefined") return [];
  try {
    const parsed: unknown = JSON.parse(window.localStorage.getItem(key(buyerId)) ?? "[]");
    return Array.isArray(parsed) ? (parsed as Activity[]) : [];
  } catch {
    return [];
  }
}

export function recordActivity(buyerId: string, entry: Activity): Activity[] {
  const next = [entry, ...readActivity(buyerId).filter((a) => a.id !== entry.id)].slice(0, LIMIT);
  window.localStorage.setItem(key(buyerId), JSON.stringify(next));
  return next;
}
