"use client";

import { useEffect, useState } from "react";
import { MOMENT } from "@/lib/going";

/** For a view that fetches what it shows: whether a moment has passed since somebody asked for something else. Until then what was
    there before stays, paler, and only then do grey boxes stand in for it. The same as from page to page (Soon). */
export function useLate(asked: string) {
  const [late, setLate] = useState(false);
  const [before, setBefore] = useState(asked);
  if (before !== asked) {
    setBefore(asked);
    setLate(false);
  }
  useEffect(() => {
    const timer = setTimeout(() => setLate(true), MOMENT);
    return () => clearTimeout(timer);
  }, [asked]);
  return late;
}

/** How something looks that is about to be replaced. An answer that comes at once changes nothing but the figures. */
export const LEAVING = "opacity-50 transition-opacity delay-150 duration-200";
