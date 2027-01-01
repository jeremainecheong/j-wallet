"use client";

import { useEffect, useState } from "react";
import type { Step } from "@/lib/demo/trip";

const SET_OFF = 60;

// Walks along the steps of a payment, one after the other. It can set off before the payment has arrived: then only so many steps
// are `sure`, and the walk waits for the next. Without it, they all are. A step is held by its name, because its number changes
// when a part reports late.
export function useWalk(steps: Step[], sure: number | null, pace: (step: Step) => number) {
  const [here, setHere] = useState<{ key: string | null; since: number }>({ key: null, since: 0 });
  const [walking, setWalking] = useState(false);
  const at = here.key === null ? -1 : steps.findIndex(({ key }) => key === here.key);
  const last = steps.length - 1;

  useEffect(() => {
    if (!walking || (sure !== null && at + 1 >= sure)) return;
    const due = here.since + (at < 0 ? SET_OFF : pace(steps[at])) - performance.now();
    const timer = window.setTimeout(
      () => {
        if (at < last) setHere({ key: steps[at + 1].key, since: performance.now() });
        else setWalking(false);
      },
      Math.max(0, due),
    );
    return () => window.clearTimeout(timer);
  }, [walking, sure, at, last, here.since, steps, pace]);

  /** Stands at a step, by its number. Before the first one without. */
  const stand = (to = -1) => setHere({ key: steps[Math.max(-1, Math.min(last, to))]?.key ?? null, since: performance.now() });
  return { at, last, walking, stand, walk: setWalking };
}
