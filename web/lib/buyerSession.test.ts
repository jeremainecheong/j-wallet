import { afterEach, beforeEach, expect, test, vi } from "vitest";

const refusing = {
  getItem: () => {
    throw new DOMException("denied", "SecurityError");
  },
  setItem: () => {
    throw new DOMException("denied", "SecurityError");
  },
  removeItem: () => {
    throw new DOMException("denied", "SecurityError");
  },
};

beforeEach(() => vi.resetModules());
afterEach(() => vi.unstubAllGlobals());

test("a retry keeps its key where the browser refuses storage inside another site's page", async () => {
  vi.stubGlobal("window", { sessionStorage: refusing, localStorage: refusing });
  const { attemptKey, clearAttemptKey, rememberAttempt, rememberedAttempt } = await import("./buyerSession");
  const key = attemptKey("ord_1");
  expect(attemptKey("ord_1")).toBe(key);
  clearAttemptKey("ord_1");
  expect(attemptKey("ord_1")).not.toBe(key);
  rememberAttempt("ord_1", { id: "att_1", guestToken: "t" });
  expect(rememberedAttempt("ord_1")).toEqual({ id: "att_1", guestToken: "t" });
});

test("a checkout on another website never learns that someone is signed in", async () => {
  vi.stubGlobal("window", { localStorage: { getItem: () => "someone" }, sessionStorage: refusing });
  const session = await import("./buyerSession");
  expect(session.signedInMark()).toBe("someone");
  session.stayGuest();
  expect(session.signedInMark()).toBeNull();
  expect(session.rememberedEmail()).toBe("");
});
