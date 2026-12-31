"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { caught, upTo, type Chase } from "@/lib/demo/chase";

const LOOK_EVERY = 200;
// The demo service gives up after twelve seconds without an answer from Flink; this is a little more patient.
const LONGEST = 25_000;

/** Why there is a recorded one instead. */
export type Why = "visitor" | "everybody" | "building" | "unavailable";

// A chase as it happens, or a recorded one where the demo cannot run another right now.
export function useChase(recording: Chase) {
  const [chase, setChase] = useState<Chase | null>(null);
  const [why, setWhy] = useState<Why | null>(null);
  const [running, setRunning] = useState(false);
  const gone = useRef<AbortController | null>(null);
  useEffect(() => () => gone.current?.abort(), []);

  const start = useCallback(async () => {
    gone.current?.abort();
    const { signal } = (gone.current = new AbortController());
    const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
    setRunning(true);
    setChase(null);
    setWhy(null);
    let refused: Why | null = null;
    try {
      refused = await live(signal, wait, setChase);
    } catch {
      refused = "unavailable";
    }
    if (signal.aborted) return;
    if (refused) {
      setWhy(refused);
      for (const started = Date.now(); ; ) {
        const now = upTo(recording, Date.now() - started);
        setChase(now);
        if (now.over) break;
        await wait(60);
        if (signal.aborted) return;
      }
    }
    setRunning(false);
  }, [recording]);

  return { chase, why, running, start };
}

async function live(signal: AbortSignal, wait: (ms: number) => Promise<unknown>, show: (chase: Chase) => void): Promise<Why | null> {
  const response = await fetch("/demo/thief/chases", { method: "POST", signal });
  const { id, error } = (await response.json()) as { id?: string; error?: string };
  if (!id) return error === "visitor" || error === "everybody" || error === "building" ? error : "unavailable";
  for (const started = Date.now(); Date.now() - started < LONGEST; ) {
    await wait(LOOK_EVERY);
    const look = await fetch(`/demo/thief/chases?id=${id}`, { signal });
    if (!look.ok) continue;
    const chase = (await look.json()) as Chase;
    if (chase.over && !caught(chase)) return "unavailable";
    show(chase);
    if (chase.over) return null;
  }
  return "unavailable";
}
