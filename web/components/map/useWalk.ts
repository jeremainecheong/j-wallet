"use client";

import { useEffect, useState } from "react";
import type { Step } from "@/lib/demo/trip";

const SET_OFF = 60;

// Walks along the steps of a payment, one after the other. It sets off before the payment has arrived: while `open`, more steps
// may still come in, and the walk waits at the last one it knows. Steps are held by name, because a part that reports late
// belongs before some that were walked already.
export function useWalk(steps: Step[], open: boolean, pace: (step: Step) => number) {
  const [here, setHere] = useState<{ key: string | null; since: number }>({ key: null, since: 0 });
  const [walking, setWalking] = useState(false);
  const at = here.key === null ? -1 : steps.findIndex(({ key }) => key === here.key);
  const last = steps.length - 1;

  useEffect(() => {
    if (!walking || (open && at >= last)) return;
    const due = here.since + (at < 0 ? SET_OFF : pace(steps[at])) - performance.now();
    const timer = window.setTimeout(
      () => {
        if (at < last) setHere({ key: steps[at + 1].key, since: performance.now() });
        else setWalking(false);
      },
      Math.max(0, due),
    );
    return () => window.clearTimeout(timer);
  }, [walking, open, at, last, here.since, steps, pace]);

  /** Stands at a step, by its number. Before the first one without. */
  const stand = (to = -1) => setHere({ key: steps[Math.max(-1, Math.min(last, to))]?.key ?? null, since: performance.now() });
  return { at, last, walking, stand, walk: setWalking };
}
