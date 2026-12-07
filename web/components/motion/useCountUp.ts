"use client";

import { useEffect, useRef, useState } from "react";

// Animates a number to its new value with an exponential ease-out. With fromZero the first value counts up from 0 once
// mounted (server HTML still shows the real figure). Jumps straight there when motion is reduced.
export function useCountUp(target: number, { ms = 900, fromZero = false }: { ms?: number; fromZero?: boolean } = {}) {
  const [value, setValue] = useState(target);
  const from = useRef(fromZero ? 0 : target);
  useEffect(() => {
    const start = from.current;
    from.current = target;
    if (start === target) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setValue(target);
      return;
    }
    const began = performance.now();
    let frame = requestAnimationFrame(function step(now) {
      const t = Math.min(1, (now - began) / ms);
      const eased = t === 1 ? 1 : 1 - Math.pow(2, -10 * t);
      setValue(Math.round(start + (target - start) * eased));
      if (t < 1) frame = requestAnimationFrame(step);
    });
    return () => cancelAnimationFrame(frame);
  }, [target, ms]);
  return value;
}
