"use client";

import { useEffect } from "react";
import { useOnline } from "@/lib/app/online";
import { cn } from "@/lib/utils";

// What makes the pages an app: they open without waiting for the network, and say so when there is none.
// className: where the offline line sits, under a header that stays put or at the very top.
export function AppRuntime({ className = "top-16" }: { className?: string }) {
  const online = useOnline();

  // After the page is done, so the first visit loads as fast as before. Left out in development, where files change.
  useEffect(() => {
    if (process.env.NODE_ENV !== "production" || !("serviceWorker" in navigator)) return;
    const register = () => void navigator.serviceWorker.register("/sw.js", { updateViaCache: "none" }).catch(() => {});
    const idle = () => ("requestIdleCallback" in window ? window.requestIdleCallback(register, { timeout: 5_000 }) : setTimeout(register, 2_000));
    if (document.readyState === "complete") idle();
    else window.addEventListener("load", idle, { once: true });
    return () => window.removeEventListener("load", idle);
  }, []);

  // Whoever is looking at the app has seen the news: the count on its icon goes, and so do the notifications.
  useEffect(() => {
    const seen = () => {
      if (document.visibilityState !== "visible" || !("serviceWorker" in navigator)) return;
      void navigator.clearAppBadge?.().catch(() => {});
      navigator.serviceWorker
        .getRegistration()
        .then((registration) => registration?.getNotifications?.())
        .then((shown) => shown?.forEach((it) => it.close()))
        .catch(() => {});
    };
    seen();
    document.addEventListener("visibilitychange", seen);
    return () => document.removeEventListener("visibilitychange", seen);
  }, []);

  return (
    <div role="status" data-offline-line className={online ? "sr-only" : cn("bg-primary text-primary-foreground sticky z-30 px-4 py-2.5 text-center text-sm font-medium", className)}>
      {online ? null : "You are offline. Nothing can be paid or sent."}
    </div>
  );
}
