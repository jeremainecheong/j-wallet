"use client";

import { useEffect } from "react";

// Keeps the screen on while a customer is meant to scan it. Browsers let go when the page is hidden, so ask again on return.
export function useScreenAwake(awake: boolean) {
  useEffect(() => {
    if (!awake || !("wakeLock" in navigator)) return;
    let lock: WakeLockSentinel | undefined;
    let over = false;
    const hold = async () => {
      if (document.visibilityState !== "visible") return;
      // Refused on low battery: the screen then dims as usual.
      lock = await navigator.wakeLock.request("screen").catch(() => undefined);
      if (over) void lock?.release();
    };
    void hold();
    document.addEventListener("visibilitychange", hold);
    return () => {
      over = true;
      document.removeEventListener("visibilitychange", hold);
      void lock?.release();
    };
  }, [awake]);
}
