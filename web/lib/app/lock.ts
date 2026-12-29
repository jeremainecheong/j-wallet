// A wallet opened with a passkey locks itself after five minutes without a request. edge_api decides that
// (BuyerSessions); this says so to the page: requests that came back LOCKED wait here until the lock screen
// (components/app/AppLock) is done, then go out again as they were.
const KEY = "jwallet.locks";
// The same as BuyerSessions::OPEN_FOR: past it the server says no, so the screen is covered before it is asked.
export const LOCKS_AFTER_MS = 5 * 60 * 1000;

// Whether the sign-in on this device locks itself. Only decides what is shown and kept here, not who gets in.
export function locksHere(): boolean {
  return window.localStorage.getItem(KEY) === "1";
}

export function setLocksHere(locks: boolean): void {
  if (locks) window.localStorage.setItem(KEY, "1");
  else window.localStorage.removeItem(KEY);
}

let locked = false;
let waiting: ((opened: boolean) => void)[] = [];
const watchers = new Set<() => void>();

export const isLocked = () => locked;

export function watchLock(changed: () => void): () => void {
  watchers.add(changed);
  return () => watchers.delete(changed);
}

function set(next: boolean) {
  locked = next;
  watchers.forEach((changed) => changed());
}

export function lock(): void {
  if (!locked) set(true);
}

// True once the wallet is open again, false when the person signed out instead or no lock screen is on this page.
export function untilUnlocked(): Promise<boolean> {
  if (watchers.size === 0) return Promise.resolve(false);
  return new Promise((resolve) => {
    waiting.push(resolve);
    lock();
  });
}

export function unlocked(opened: boolean): void {
  const then = waiting;
  waiting = [];
  set(false);
  then.forEach((resolve) => resolve(opened));
}
