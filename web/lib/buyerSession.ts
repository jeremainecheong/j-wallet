import { forgetBalance } from "./app/lastBalance";
import { setLocksHere } from "./app/lock";

// The session itself is in a cookie page scripts cannot read (lib/buyer/session.ts). This mark only says that someone
// signed in here, and changes with each sign-in: a page uses it to skip requests that would come back signed out, and to
// tell an answer for this sign-in from one for the last. It is worth nothing to anyone who copies it.
export const SIGNED_IN_KEY = "jwallet.signedIn";
// The last address that signed in on this device, so the next sign-in starts
// with it filled in (the way a consumer wallet recognises a returning buyer).
const EMAIL_KEY = "jwallet.lastEmail";

// On another shop's website our checkout is always a guest's: a session must never be one careless tap away inside
// somebody else's page. Set before the page asks for anything.
let guestOnly = false;
export const stayGuest = () => void (guestOnly = true);
export const isGuestOnly = () => guestOnly;

// What an attempt needs across reloads. A browser that refuses storage inside another site's page throws on touching it;
// then it lasts as long as the page.
const kept = new Map<string, string>();
const tab = {
  getItem: (name: string) => within(() => window.sessionStorage.getItem(name)) ?? kept.get(name) ?? null,
  setItem(name: string, value: string) {
    kept.set(name, value);
    within(() => window.sessionStorage.setItem(name, value));
  },
  removeItem(name: string) {
    kept.delete(name);
    within(() => window.sessionStorage.removeItem(name));
  },
};

function within<T>(touch: () => T): T | null {
  try {
    return touch();
  } catch {
    return null;
  }
}

export function rememberedEmail(): string {
  if (typeof window === "undefined" || guestOnly) return "";
  return window.localStorage.getItem(EMAIL_KEY) ?? "";
}

export function rememberEmail(email: string): void {
  window.localStorage.setItem(EMAIL_KEY, email);
}

export function forgetEmail(): void {
  window.localStorage.removeItem(EMAIL_KEY);
}

export function signedInMark(): string | null {
  if (typeof window === "undefined" || guestOnly) return null;
  return window.localStorage.getItem(SIGNED_IN_KEY);
}

// locks: the wallet asks for a passkey on this device after a while.
export function markSignedIn({ locks = false }: { locks?: boolean } = {}): void {
  setLocksHere(locks);
  window.localStorage.setItem(SIGNED_IN_KEY, crypto.randomUUID());
}

// Whoever holds the device next finds nothing of this buyer's: not the balance, nor a count on the app's icon.
export function markSignedOut(): void {
  window.localStorage.removeItem(SIGNED_IN_KEY);
  forgetBalance();
  setLocksHere(false);
  void navigator.clearAppBadge?.().catch(() => {});
}

// Ends the session on this device and its notifications, and forgets whose it was. A session that merely ran out keeps the
// address filled in.
// keepEmail: the same person is about to sign in again with a code.
export async function signOut({ keepEmail = false }: { keepEmail?: boolean } = {}): Promise<void> {
  markSignedOut();
  if (!keepEmail) forgetEmail();
  const pushEndpoint = keepEmail ? null : await import("./app/push").then(({ leavePush }) => leavePush()).catch(() => null);
  const response = await fetch("/session", { method: "DELETE", body: JSON.stringify({ pushEndpoint }) });
  if (!response.ok) throw new Error("Could not sign you out. Check your connection and try again.");
}

// One idempotency key per checkout attempt, kept across reloads in this tab so
// a retry after a timeout cannot pay twice. Cleared once the payment is known.
export function attemptKey(orderId: string): string {
  const name = `jwallet.checkout.${orderId}`;
  const existing = tab.getItem(name);
  if (existing) return existing;
  const key = crypto.randomUUID();
  tab.setItem(name, key);
  return key;
}

export function clearAttemptKey(orderId: string): void {
  tab.removeItem(`jwallet.checkout.${orderId}`);
}

// The card payment attempt in flight for an order, so a reload can resume
// following it instead of showing a stuck order. guestToken is what lets
// someone without an account follow theirs.
export type RememberedAttempt = { id: string; guestToken?: string };

const attemptName = (orderId: string) => `jwallet.checkout.${orderId}.attempt`;

export function rememberAttempt(orderId: string, attempt: RememberedAttempt): void {
  tab.setItem(attemptName(orderId), JSON.stringify(attempt));
}

export function rememberedAttempt(orderId: string): RememberedAttempt | null {
  const saved = tab.getItem(attemptName(orderId));
  if (!saved) return null;
  // Tabs opened before guests could pay kept the bare id.
  return saved.startsWith("{") ? (JSON.parse(saved) as RememberedAttempt) : { id: saved };
}

export function forgetAttempt(orderId: string): void {
  tab.removeItem(attemptName(orderId));
}

// Shows a gift card to whoever bought it without an account.
const giftName = (orderId: string) => `jwallet.gift.${orderId}`;
export const rememberGift = (orderId: string, token: string): void => tab.setItem(giftName(orderId), token);
export const giftToken = (orderId: string): string | null => tab.getItem(giftName(orderId));
