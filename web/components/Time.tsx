"use client";

import { useSyncExternalStore } from "react";
import { clockTime, dayIn, hourIn } from "@/lib/merchant/format";

const never = () => () => {};

// A moment in the reader's own time zone. The server cannot know the zone, so
// it writes UTC and the browser corrects it as the page wakes up.
export function Time({ at, empty = "Not yet", day = false, hour = false, className }: { at: number | null | undefined; empty?: string; day?: boolean | "with year"; hour?: boolean; className?: string }) {
  const zone = useSyncExternalStore(
    never,
    () => Intl.DateTimeFormat().resolvedOptions().timeZone,
    () => "UTC",
  );
  if (!at) return <span className={className}>{empty}</span>;
  return (
    <time className={className} dateTime={new Date(at * 1000).toISOString()}>
      {hour ? hourIn(at, zone) : day ? dayIn(at, zone, day === "with year") : clockTime(at, zone)}
    </time>
  );
}
