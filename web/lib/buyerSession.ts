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

export function markSignedIn(): void {
  window.localStorage.setItem(SIGNED_IN_KEY, crypto.randomUUID());
}

export function markSignedOut(): void {
  window.localStorage.removeItem(SIGNED_IN_KEY);
}

// Ends the session on this device.
export async function signOut(): Promise<void> {
  markSignedOut();
  const response = await fetch("/session", { method: "DELETE" });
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
// following it instead of showing a stuck order.
export function rememberAttempt(orderId: string, attemptId: string): void {
  window.sessionStorage.setItem(
    `jwallet.checkout.${orderId}.attempt`,
    attemptId,
  );
}

export function rememberedAttempt(orderId: string): string | null {
  return window.sessionStorage.getItem(`jwallet.checkout.${orderId}.attempt`);
}

export function forgetAttempt(orderId: string): void {
  window.sessionStorage.removeItem(`jwallet.checkout.${orderId}.attempt`);
}
