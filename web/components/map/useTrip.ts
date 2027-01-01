"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import type { TripWire, Way } from "@/lib/demo/trip";

const LOOK_EVERY = 350;
// After this long without news it is worth saying that it takes longer than usual.
const LATE = 2_500;
// A server that has not taken the payment on by then will not soon. Nobody should stand at a button that only turns.
const TAKEN_ON = 8_000;
// The demo service stops waiting for its last part after twelve seconds; this is a little more patient.
const LONGEST = 14_000;

export type Whose = "mine" | "another" | "recorded";
export type No = { why: "visitor" | "everybody" | "building" | "unavailable"; until: number };

// The payment on the map: the latest somebody sent, or a recorded one when there is none, until the visitor sends their own.
export function useTrip(recorded: TripWire) {
  const [trip, setTrip] = useState<{ wire: TripWire; whose: Whose } | null>(null);
  /** The visitor's own while it is on its way: what has been heard of it so far, which at first is nothing. */
  const [live, setLive] = useState<TripWire | null>(null);
  const [late, setLate] = useState(false);
  const [no, setNo] = useState<No | null>(null);
  const own = useRef<AbortController | null>(null);

  useEffect(() => {
    const gone = new AbortController();
    void (async () => {
      let latest: TripWire | null = null;
      try {
        const response = await fetch("/demo/map/trips", { signal: gone.signal });
        if (response.ok) latest = (await response.json()) as TripWire | null;
      } catch {
        // The recorded one is always there.
      }
      if (!gone.signal.aborted) setTrip((was) => was ?? (latest ? { wire: latest, whose: "another" } : { wire: recorded, whose: "recorded" }));
    })();
    return () => {
      gone.abort();
      own.current?.abort();
    };
  }, [recorded]);

  const send = useCallback(
    async (way: Way): Promise<boolean> => {
      // One before it is no longer followed.
      own.current?.abort();
      const { signal } = (own.current = new AbortController());
      let heard: TripWire = { ...recorded, id: "", way, at: Math.round(Date.now() / 1000), over: false, spans: [], marks: [] };
      let quiet = 0;
      const news = (wire: TripWire) => {
        setLive((heard = wire));
        setLate(false);
        window.clearTimeout(quiet);
        quiet = window.setTimeout(() => setLate(true), LATE);
      };
      const refused = (why: No["why"], wait = 0) => setNo({ why, until: wait ? Date.now() + wait * 1000 : 0 });
      const pressed = Date.now();
      setNo(null);
      news(heard);
      try {
        const response = await within(TAKEN_ON, signal, (until) => fetch("/demo/map/trips", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ way }), signal: until }));
        const { id, error, wait } = (await response.json()) as { id?: string; error?: string; wait?: number };
        if (signal.aborted) return false;
        if (!response.ok || !id) {
          refused(error === "visitor" || error === "everybody" || error === "building" ? error : "unavailable", wait);
          return false;
        }
        while (!heard.over && Date.now() - pressed < LONGEST) {
          await new Promise((resolve) => setTimeout(resolve, LOOK_EVERY));
          const wire = await within(LATE, signal, async (until) => {
            const look = await fetch(`/demo/map/trips?id=${id}`, { signal: until });
            return look.ok ? ((await look.json()) as TripWire) : null;
          }).catch(() => null);
          if (signal.aborted) return false;
          if (wire && (wire.over || wire.spans.length + wire.marks.length > heard.spans.length + heard.marks.length)) news(wire);
        }
        // A part that is silent for that long is left out of the story. Without its payment there is no story.
        if (heard.marks.some(({ kind }) => kind === "booked")) {
          setTrip({ wire: heard, whose: "mine" });
          return true;
        }
        refused("unavailable");
      } catch {
        if (!signal.aborted) refused("unavailable");
      } finally {
        window.clearTimeout(quiet);
        if (!signal.aborted) {
          setLive(null);
          setLate(false);
        }
      }
      return false;
    },
    [recorded],
  );

  return { trip, live, late, no, send };
}

// Does something for so long and no longer, and stops with the signal it is given.
async function within<T>(ms: number, signal: AbortSignal, what: (until: AbortSignal) => Promise<T>): Promise<T> {
  const until = new AbortController();
  const stop = () => until.abort();
  const timer = window.setTimeout(stop, ms);
  signal.addEventListener("abort", stop);
  try {
    return await what(until.signal);
  } finally {
    window.clearTimeout(timer);
    signal.removeEventListener("abort", stop);
  }
}
