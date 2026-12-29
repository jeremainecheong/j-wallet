"use client";

import { useEffect, useRef, useState } from "react";
import type { DemoEvent, DemoLive, DemoRole, DemoStatus } from "@/lib/demo/config";
import { merge } from "@/lib/demo/feed";

const EVERY = 3000;

// Follows the demo world while the tab is in view. onEvents hears only what is new since the last answer, not the
// handful of recent events that the first one opens with.
export function useDemoLive(role: DemoRole | null, active: boolean, onEvents?: (events: DemoEvent[]) => void) {
  const [status, setStatus] = useState<DemoStatus | null>(null);
  const [events, setEvents] = useState<DemoEvent[]>([]);
  const [shared, setShared] = useState(true);
  const cursor = useRef<number | null>(null);
  const hear = useRef(onEvents);
  useEffect(() => {
    hear.current = onEvents;
  });

  useEffect(() => {
    if (!active) return;
    const abort = new AbortController();
    let timer: number | undefined;
    const ask = async () => {
      if (document.visibilityState === "visible") {
        try {
          const response = await fetch("/demo/live", {
            method: "POST",
            headers: { "content-type": "application/json" },
            body: JSON.stringify({ role, since: cursor.current }),
            signal: abort.signal,
          });
          if (response.ok) {
            const live = (await response.json()) as DemoLive;
            const restarted = cursor.current !== null && live.cursor < cursor.current;
            const first = cursor.current === null || restarted;
            cursor.current = live.cursor;
            setShared(live.shared);
            setStatus({ state: live.state, percent: live.percent, step: live.step });
            setEvents((seen) => merge(restarted ? [] : seen, live.events));
            if (!first && live.events.length > 0) hear.current?.(live.events);
          }
        } catch {
          // Ask again shortly: the world may be restarting.
        }
      }
      if (!abort.signal.aborted) timer = window.setTimeout(ask, EVERY);
    };
    void ask();
    return () => {
      abort.abort();
      window.clearTimeout(timer);
    };
  }, [role, active]);

  return { status, events, shared };
}
