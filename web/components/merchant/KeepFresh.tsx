"use client";

import { useRouter } from "next/navigation";
import { useEffect } from "react";

const EVERY = 4000;
const SLOWER_AFTER = 30; // looks, about two minutes
const STOP_AFTER = 90;

// Looks again while a payment is expected, so an order turns paid in front of
// the shop. Slows down, rests while the tab is hidden, and looks at once when
// the tab comes back.
export function KeepFresh() {
  const router = useRouter();
  useEffect(() => {
    let looks = 0;
    let timer: ReturnType<typeof setTimeout>;
    const next = () => {
      clearTimeout(timer);
      if (document.hidden || looks >= STOP_AFTER) return;
      timer = setTimeout(look, looks < SLOWER_AFTER ? EVERY : EVERY * 4);
    };
    const look = () => {
      looks += 1;
      router.refresh();
      next();
    };
    const back = () => {
      clearTimeout(timer);
      if (document.hidden) return;
      looks = 0;
      look();
    };
    next();
    document.addEventListener("visibilitychange", back);
    return () => {
      clearTimeout(timer);
      document.removeEventListener("visibilitychange", back);
    };
  }, [router]);
  return null;
}
