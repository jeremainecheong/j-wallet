"use client";

import { useRouter } from "next/navigation";
import { useEffect, useEffectEvent } from "react";
import { PLACE_CHANGED } from "@/lib/till/browser";
import { useSaved } from "@/lib/till/store";
import { usePlace } from "./usePlace";

const AWAY_MS = 5 * 60_000;

// Locks a till nobody has touched for five minutes, so the next sale is not in the wrong name. Never while a customer is
// paying. It also asks again when jwallet no longer knows who or where this till is.
export function AwayLock({ shop, locks }: { shop: string; locks: boolean }) {
  const router = useRouter();
  const { leave } = usePlace(shop);
  const [{ sale }] = useSaved(shop);
  const away = useEffectEvent(() => {
    if (locks && !sale) void leave();
  });
  useEffect(() => {
    let timer = setTimeout(() => away(), AWAY_MS);
    const touched = () => {
      clearTimeout(timer);
      timer = setTimeout(() => away(), AWAY_MS);
    };
    const ask = () => router.refresh();
    for (const event of ["pointerdown", "keydown"]) window.addEventListener(event, touched);
    window.addEventListener(PLACE_CHANGED, ask);
    return () => {
      clearTimeout(timer);
      for (const event of ["pointerdown", "keydown"]) window.removeEventListener(event, touched);
      window.removeEventListener(PLACE_CHANGED, ask);
    };
    // A finished sale starts the wait again.
  }, [router, sale]);
  return null;
}
