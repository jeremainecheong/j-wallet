"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { caught, upTo, type Chase } from "@/lib/demo/chase";
import { within } from "@/lib/within";

const LOOK_EVERY = 200;
// The demo service gives up after twelve seconds without an answer from Flink; this is a little more patient.
const LONGEST = 25_000;
// A server that says nothing for that long will not soon. The recorded one plays instead.
const SILENT = 8_000;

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
  const { id, error } = await within(SILENT, async (until) => (await (await fetch("/demo/thief/chases", { method: "POST", signal: until })).json()) as { id?: string; error?: string }, signal);
  if (!id) return error === "visitor" || error === "everybody" || error === "building" ? error : "unavailable";
  const look = async (until: AbortSignal) => {
    const response = await fetch(`/demo/thief/chases?id=${id}`, { signal: until });
    return response.ok ? ((await response.json()) as Chase) : null;
  };
  for (let started = Date.now(), heard = started; Date.now() - started < LONGEST && Date.now() - heard < SILENT; ) {
    await wait(LOOK_EVERY);
    const chase = await within(SILENT, look, signal).catch(() => null);
    if (signal.aborted) break;
    if (!chase) continue;
    heard = Date.now();
    if (chase.over && !caught(chase)) break;
    show(chase);
    if (chase.over) return null;
  }
  return "unavailable";
}
