"use client";

import { useEffect, useEffectEvent, useState } from "react";
import type { PassUse, PassesToday } from "@/lib/merchant/subscriptions";
import { tillFetch } from "./browser";

// Asks what was used today for as long as somebody is looking, and says which ones are new since the last look.
export function usePasses(shop: string, first: PassesToday, everyMs: number, onNew: (uses: PassUse[]) => void) {
  const [passes, setPasses] = useState(first);
  const [reached, setReached] = useState(true);
  const heard = useEffectEvent((next: PassesToday) => {
    const known = new Set(passes.uses.map((use) => use.id));
    const fresh = next.uses.filter((use) => !known.has(use.id));
    setPasses(next);
    if (fresh.length > 0) onNew(fresh);
  });
  useEffect(() => {
    let over = false;
    let timer: ReturnType<typeof setTimeout>;
    const look = async () => {
      clearTimeout(timer);
      if (document.visibilityState === "visible") {
        try {
          const next = await tillFetch<PassesToday>(shop, "/passes");
          if (over) return;
          setReached(true);
          heard(next);
        } catch {
          if (!over) setReached(false);
        }
      }
      if (!over) timer = setTimeout(look, everyMs);
    };
    timer = setTimeout(look, everyMs);
    document.addEventListener("visibilitychange", look);
    return () => {
      over = true;
      clearTimeout(timer);
      document.removeEventListener("visibilitychange", look);
    };
  }, [shop, everyMs]);
  return { passes, reached, setPasses };
}
