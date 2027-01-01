"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { add, over, type Burst, type Hall, type HallWire, type Trouble } from "@/lib/demo/burst";
import { within } from "@/lib/within";

const WHILE_RUNNING = 200;
const NEARLY_READY = 800; // counting done, the wallets are being evened out
const AT_REST = 4000;
const NO_ANSWER = 1000;
// After this long without a word from the server the page says so, and nobody stands at a button that only turns.
const SILENT = 8000;

/** missed: the one just fired was never taken on. unavailable: nothing at all is heard from the server. */
export type No = { why: "busy" | "visitor" | "everybody" | "building" | "missed" | "unavailable"; until: number };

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
  const heard = useRef(0);
  const look = useRef<() => void>(() => {});

  useEffect(() => {
    const abort = new AbortController();
    let timer: number | undefined;
    let asking = false;
    // What is new since the last look, or null when the server does not say.
    const news = async (signal: AbortSignal) => {
      const seen = known.current;
      const query = seen && !over(seen) ? `?id=${seen.id}&answers=${seen.answers.length}&samples=${seen.samples.length}` : "";
      const response = await fetch(`/demo/engine/bursts${query}`, { signal });
      if (response.status === 409) return "building";
      return response.ok ? ((await response.json()) as HallWire) : null;
    };
    const ask = async () => {
      window.clearTimeout(timer);
      if (asking) return;
      asking = true;
      let silent = false;
      if (document.visibilityState === "visible") {
        const told = await within(SILENT, news, abort.signal).catch(() => null);
        if (abort.signal.aborted) return;
        silent = told === null;
        if (!silent) heard.current = Date.now();
        if (told === "building") setNo({ why: told, until: 0 });
        else if (told) {
          const { burst: wire, ...rest } = told;
          const seen = known.current;
          setHall(rest);
          ready.current = rest.ready;
          setNo((was) => (was?.why === "building" || was?.why === "unavailable" ? null : was));
          // A finished burst comes whole each time and does not change.
          if (wire && !(seen && over(seen) && seen.id === wire.id)) setBurst((known.current = add(seen && !over(seen) ? seen : null, wire)));
        } else if (Date.now() - heard.current > SILENT) setNo({ why: "unavailable", until: 0 });
      }
      asking = false;
      const running = known.current && !over(known.current);
      timer = window.setTimeout(ask, silent ? NO_ANSWER : running ? WHILE_RUNNING : known.current && !ready.current ? NEARLY_READY : AT_REST);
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
      const answer = await within(SILENT, async (signal) => {
        const response = await fetch("/demo/engine/bursts", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ size, trouble }),
          signal,
        });
        fired = response.ok;
        return (await response.json()) as { id?: string; error?: No["why"]; wait?: number };
      });
      heard.current = Date.now();
      if (fired) setMine(answer.id ?? null);
      else setNo({ why: answer.error && answer.error !== "unavailable" ? answer.error : "missed", until: Date.now() + (answer.wait ?? 0) * 1000 });
    } catch {
      fired = false;
      setNo({ why: "missed", until: 0 });
    }
    setFiring(false);
    look.current();
    return fired;
  }, []);

  return { hall, burst, no, firing, mine, fire };
}
