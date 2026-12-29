import { afterEach, describe, expect, it, vi } from "vitest";
import { isLocked, unlocked, untilUnlocked, watchLock } from "./lock";

afterEach(() => unlocked(false));

describe("the lock", () => {
  it("holds every waiting request until the wallet is open", async () => {
    const changed = vi.fn();
    const stop = watchLock(changed);
    const answers = Promise.all([untilUnlocked(), untilUnlocked()]);
    expect(isLocked()).toBe(true);
    expect(changed).toHaveBeenCalledTimes(1);
    unlocked(true);
    expect(await answers).toEqual([true, true]);
    expect(isLocked()).toBe(false);
    stop();
  });

  it("lets go of requests when the person signs out instead", async () => {
    const stop = watchLock(() => {});
    const answer = untilUnlocked();
    unlocked(false);
    expect(await answer).toBe(false);
    stop();
  });

  it("does not wait on a page that has no lock screen", async () => {
    expect(await untilUnlocked()).toBe(false);
    expect(isLocked()).toBe(false);
  });
});
