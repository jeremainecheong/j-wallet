"use client";

import { useEffect, useOptimistic } from "react";
import { onSetOut } from "@/lib/going";

/** A thin line along the top while the next page is on its way. It waits a quarter of a second, so most clicks never show it. */
export function Going() {
  const [going, go] = useOptimistic(false);
  useEffect(() => onSetOut(() => go(true)), [go]);
  return going && <div aria-hidden className="going pointer-events-none fixed inset-x-0 top-[env(safe-area-inset-top)] z-[100] h-0.5 origin-left print:hidden" />;
}
