"use client";

import dynamic from "next/dynamic";
import { useEffect, useSyncExternalStore } from "react";
import { isLocked, lock, LOCKS_AFTER_MS, locksHere, watchLock } from "@/lib/app/lock";

const LockScreen = dynamic(() => import("./LockScreen").then((m) => m.LockScreen), { ssr: false });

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
