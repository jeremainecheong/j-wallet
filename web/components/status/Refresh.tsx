"use client";

import { useEffect } from "react";
import { useFreshen } from "@/components/shell/useFreshen";

// Looks again every so often while someone is looking, and at once when they come back.
export function Refresh({ seconds }: { seconds: number }) {
  const freshen = useFreshen();
  useEffect(() => {
    const look = () => {
      if (!document.hidden) void freshen();
    };
    const timer = setInterval(look, seconds * 1000);
    document.addEventListener("visibilitychange", look);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", look);
    };
  }, [freshen, seconds]);
  return null;
}
