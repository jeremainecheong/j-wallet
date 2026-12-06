// The buyer's session token from edge_api's verifySignIn (or the sandbox
// demoSignIn). A production deployment would move it to an httpOnly cookie.
const TOKEN_KEY = "jwallet.buyerToken";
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

export function readBuyerToken(): string | null {
  if (typeof window === "undefined") return null;
  return window.localStorage.getItem(TOKEN_KEY);
}

export function saveBuyerToken(token: string): void {
  window.localStorage.setItem(TOKEN_KEY, token);
}

export function clearBuyerToken(): void {
  window.localStorage.removeItem(TOKEN_KEY);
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
