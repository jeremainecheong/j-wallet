"use client";

import { useRouter } from "next/navigation";
import { useCallback } from "react";
import { freshen } from "./freshen";

let asking = false;

/** For a page that looks again by itself: brings it up to date and keeps what the browser has fetched ahead for the links on it.
    `router.refresh()` throws that away, and then every look asks for each page of the menu again. */
export function useFreshen() {
  const router = useRouter();
  return useCallback(async () => {
    if (asking) return;
    asking = true;
    try {
      await freshen();
    } catch {
      router.refresh(); // knows what to do without a connection, and after a release
    } finally {
      asking = false;
    }
  }, [router]);
}
