"use client";

import { Suspense, use } from "react";
import { aMoment } from "@/lib/going";

/** What a page has to ask for. After a click the page before stays until it is there, or for a moment at most (lib/going).
    Only then does the fallback stand in for it, and on a page opened from outside at once. */
export function Soon({ fallback = null, children }: { fallback?: React.ReactNode; children: React.ReactNode }) {
  return <Suspense fallback={<Late>{fallback}</Late>}>{children}</Suspense>;
}

function Late({ children }: { children: React.ReactNode }) {
  const over = aMoment();
  if (over) use(over);
  return children;
}
