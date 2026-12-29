import { forgetBalance } from "./app/lastBalance";
import { setLocksHere } from "./app/lock";

// The session itself is in a cookie page scripts cannot read (lib/buyer/session.ts). This mark only says that someone
// signed in here, and changes with each sign-in: a page uses it to skip requests that would come back signed out, and to
// tell an answer for this sign-in from one for the last. It is worth nothing to anyone who copies it.
export const SIGNED_IN_KEY = "jwallet.signedIn";
// The last address that signed in on this device, so the next sign-in starts
// with it filled in (the way a consumer wallet recognises a returning buyer).
const EMAIL_KEY = "jwallet.lastEmail";

export function rememberedEmail(): string {
  if (typeof window === "undefined") return "";
  return window.localStorage.getItem(EMAIL_KEY) ?? "";
}

export function rememberEmail(email: string): void {
  window.localStorage.setItem(EMAIL_KEY, email);
}

export function forgetEmail(): void {
  window.localStorage.removeItem(EMAIL_KEY);
}

export function signedInMark(): string | null {
  if (typeof window === "undefined") return null;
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
  const existing = window.sessionStorage.getItem(name);
  if (existing) return existing;
  const key = crypto.randomUUID();
  window.sessionStorage.setItem(name, key);
  return key;
}

export function clearAttemptKey(orderId: string): void {
  window.sessionStorage.removeItem(`jwallet.checkout.${orderId}`);
}

// The card payment attempt in flight for an order, so a reload can resume
// following it instead of showing a stuck order. guestToken is what lets
// someone without an account follow theirs.
export type RememberedAttempt = { id: string; guestToken?: string };

const attemptName = (orderId: string) => `jwallet.checkout.${orderId}.attempt`;

export function rememberAttempt(orderId: string, attempt: RememberedAttempt): void {
  window.sessionStorage.setItem(attemptName(orderId), JSON.stringify(attempt));
}

export function rememberedAttempt(orderId: string): RememberedAttempt | null {
  const saved = window.sessionStorage.getItem(attemptName(orderId));
  if (!saved) return null;
  // Tabs opened before guests could pay kept the bare id.
  return saved.startsWith("{") ? (JSON.parse(saved) as RememberedAttempt) : { id: saved };
}

export function forgetAttempt(orderId: string): void {
  window.sessionStorage.removeItem(attemptName(orderId));
}
