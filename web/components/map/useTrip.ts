"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import type { TripWire, Way } from "@/lib/demo/trip";

const LOOK_EVERY = 350;
// The demo service stops waiting for its last part after twelve seconds; this is a little more patient.
const LONGEST = 20_000;

export type Whose = "mine" | "another" | "recorded";
export type No = { why: "visitor" | "everybody" | "building" | "unavailable"; until: number };

// The payment on the map: the latest somebody sent, or a recorded one when there is none, until the visitor sends their own.
export function useTrip(recorded: TripWire) {
  const [trip, setTrip] = useState<{ wire: TripWire; whose: Whose } | null>(null);
  const [sending, setSending] = useState(false);
  /** How many parts have said something about the payment that is on its way. */
  const [heard, setHeard] = useState(0);
  const [no, setNo] = useState<No | null>(null);
  const gone = useRef(new AbortController());

  useEffect(() => {
    const abort = (gone.current = new AbortController());
    void (async () => {
      let latest: TripWire | null = null;
      try {
        const response = await fetch("/demo/map/trips", { signal: abort.signal });
        if (response.ok) latest = (await response.json()) as TripWire | null;
      } catch {
        // The recorded one is always there.
      }
      if (!abort.signal.aborted) setTrip((was) => was ?? (latest ? { wire: latest, whose: "another" } : { wire: recorded, whose: "recorded" }));
    })();
    return () => abort.abort();
  }, [recorded]);

  const send = useCallback(async (way: Way): Promise<boolean> => {
    const { signal } = gone.current;
    setSending(true);
    setHeard(0);
    setNo(null);
    try {
      const response = await fetch("/demo/map/trips", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ way }), signal });
      const answer = (await response.json()) as { id?: string; error?: string; wait?: number };
      if (!response.ok || !answer.id) {
        const why = answer.error === "visitor" || answer.error === "everybody" || answer.error === "building" ? answer.error : "unavailable";
        setNo({ why, until: Date.now() + (answer.wait ?? 0) * 1000 });
        return false;
      }
      for (const started = Date.now(); Date.now() - started < LONGEST; ) {
        await new Promise((resolve) => setTimeout(resolve, LOOK_EVERY));
        const look = await fetch(`/demo/map/trips?id=${answer.id}`, { signal });
        if (!look.ok) continue;
        const wire = (await look.json()) as TripWire;
        setHeard(new Set(wire.spans.map(({ service }) => service)).size);
        if (!wire.over) continue;
        setTrip({ wire, whose: "mine" });
        return true;
      }
      setNo({ why: "unavailable", until: 0 });
    } catch {
      if (!signal.aborted) setNo({ why: "unavailable", until: 0 });
    } finally {
      if (!signal.aborted) setSending(false);
    }
    return false;
  }, []);

  return { trip, sending, heard, no, send };
}
