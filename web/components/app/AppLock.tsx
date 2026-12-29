"use client";

import { useEffect, useSyncExternalStore } from "react";
import { lazily, PartMissing } from "@/components/app/lazily";
import { isLocked, lock, LOCKS_AFTER_MS, locksHere, watchLock } from "@/lib/app/lock";

// Whatever happens to its code, what is behind it stays covered.
const LockScreen = lazily(() => import("./LockScreen").then((m) => m.LockScreen), {
  loading: <div className="bg-background fixed inset-0 z-[70]" />,
  missing: (props) => (
    <div className="bg-background fixed inset-0 z-[70] grid place-items-center p-6">
      <PartMissing {...props} />
    </div>
  ),
});

// Covers a wallet that locked itself. Coming back after the wait covers it at once, before any request says so.
export function AppLock() {
  const locked = useSyncExternalStore(watchLock, isLocked, () => false);
  useEffect(() => {
    let left: number | null = null;
    const look = () => {
      if (document.hidden) left = Date.now();
      else if (left !== null && Date.now() - left > LOCKS_AFTER_MS && locksHere()) lock();
    };
    document.addEventListener("visibilitychange", look);
    return () => document.removeEventListener("visibilitychange", look);
  }, []);
  return locked ? <LockScreen /> : null;
}
