import { afterEach, beforeEach, expect, test, vi } from "vitest";

beforeEach(() => {
  vi.useFakeTimers();
  vi.resetModules();
  vi.stubGlobal("location", new URL("https://jwallet.example/dashboard"));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

test("the first page waits for nothing, and a click waits half a second at most", async () => {
  const { aMoment, setOut } = await import("./going");
  expect(aMoment()).toBeNull();
  setOut("/dashboard/links");
  const over = vi.fn();
  void aMoment()?.then(over);
  await vi.advanceTimersByTimeAsync(499);
  expect(over).not.toHaveBeenCalled();
  await vi.advanceTimersByTimeAsync(1);
  expect(over).toHaveBeenCalled();
});

test("whoever listens hears where somebody is going, until they stop", async () => {
  const { onSetOut, setOut } = await import("./going");
  const tell = vi.fn();
  const stop = onSetOut(tell);
  setOut("/dashboard/customers?q=ada");
  setOut("?status=paid");
  expect(tell.mock.calls).toEqual([["/dashboard/customers"], ["/dashboard"]]);
  stop();
  setOut("/dashboard/links");
  expect(tell).toHaveBeenCalledTimes(2);
});
