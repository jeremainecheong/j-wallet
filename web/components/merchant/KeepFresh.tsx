"use client";

import { useEffect } from "react";
import { useFreshen } from "@/components/shell/useFreshen";

const EVERY = 4000;
const SLOWER_AFTER = 30; // looks, about two minutes
const STOP_AFTER = 90;

// Looks again while a payment is expected, so an order turns paid in front of
// the shop. Slows down, rests while the tab is hidden, and looks at once when
// the tab comes back.
export function KeepFresh() {
  const freshen = useFreshen();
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
      void freshen();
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
  }, [freshen]);
  return null;
}
