"use client";

import { useOffline } from "next/offline";
import { useEffect } from "react";
import { toast } from "sonner";

// A page is on its way and there is no connection. Next waits and asks again (useOffline in next.config.ts), so it only has to be
// said. Pages with a line of their own for that (AppRuntime) say it there.
export function Lost() {
  const lost = useOffline();
  useEffect(() => {
    if (!lost || (!navigator.onLine && document.querySelector("[data-offline-line]"))) return;
    const note = toast.loading("No connection. This page goes on by itself once it is back.", { duration: Infinity });
    return () => void toast.dismiss(note);
  }, [lost]);
  return null;
}
