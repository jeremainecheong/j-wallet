"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { add, over, type Burst, type Hall, type HallWire, type Trouble } from "@/lib/demo/burst";

const WHILE_RUNNING = 200;
const NEARLY_READY = 800; // counting done, the wallets are being evened out
const AT_REST = 4000;

export type No = { why: "busy" | "visitor" | "everybody" | "building" | "unavailable"; until: number };

// Follows the latest burst, whoever fired it, and fires new ones. Asks often only while one runs and the tab is in view.
export function useBursts() {
  const [hall, setHall] = useState<Hall | null>(null);
  const [burst, setBurst] = useState<Burst | null>(null);
  const [no, setNo] = useState<No | null>(null);
  const [firing, setFiring] = useState(false);
  // Which burst this visitor fired.
  const [mine, setMine] = useState<string | null>(null);
  const known = useRef<Burst | null>(null);
  const ready = useRef(false);
  const look = useRef<() => void>(() => {});

  useEffect(() => {
    const abort = new AbortController();
    let timer: number | undefined;
    let asking = false;
    const ask = async () => {
      window.clearTimeout(timer);
      if (asking) return;
      asking = true;
      if (document.visibilityState === "visible") {
        try {
          const seen = known.current;
          const query = seen && !over(seen) ? `?id=${seen.id}&answers=${seen.answers.length}&samples=${seen.samples.length}` : "";
          const response = await fetch(`/demo/engine/bursts${query}`, { signal: abort.signal });
          if (response.ok) {
            const { burst: wire, ...rest } = (await response.json()) as HallWire;
            setHall(rest);
            ready.current = rest.ready;
            setNo((was) => (was?.why === "building" || was?.why === "unavailable" ? null : was));
            // A finished burst comes whole each time and does not change.
            if (wire && !(seen && over(seen) && seen.id === wire.id)) setBurst((known.current = add(seen && !over(seen) ? seen : null, wire)));
          } else {
            setNo({ why: response.status === 409 ? "building" : "unavailable", until: 0 });
          }
        } catch {
          // Asks again below.
        }
      }
      asking = false;
      const running = known.current && !over(known.current);
      if (!abort.signal.aborted) timer = window.setTimeout(ask, running ? WHILE_RUNNING : known.current && !ready.current ? NEARLY_READY : AT_REST);
    };
    look.current = () => void ask();
    void ask();
    const back = () => document.visibilityState === "visible" && void ask();
    document.addEventListener("visibilitychange", back);
    return () => {
      abort.abort();
      window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", back);
    };
  }, []);

  const fire = useCallback(async (size: number, trouble: Trouble): Promise<boolean> => {
    let fired = false;
    setFiring(true);
    setNo(null);
    try {
      const response = await fetch("/demo/engine/bursts", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ size, trouble }),
      });
      const answer = (await response.json()) as { id?: string; error?: No["why"]; wait?: number };
      fired = response.ok;
      if (fired) setMine(answer.id ?? null);
      else setNo({ why: answer.error ?? "unavailable", until: Date.now() + (answer.wait ?? 0) * 1000 });
    } catch {
      setNo({ why: "unavailable", until: 0 });
    }
    setFiring(false);
    look.current();
    return fired;
  }, []);

  return { hall, burst, no, firing, mine, fire };
}
