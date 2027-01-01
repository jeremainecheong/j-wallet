"use client";

import { useEffect, useLayoutEffect, useRef } from "react";
import type { Pot } from "@/graphql/savings";
import { calm } from "@/lib/motion/calm";
import { potColours, potLevel } from "./PotCoin";

// The surface is a row of columns that pull on their neighbours. Everything is in percent of the pot, so a pot can have any size.
const N = 26;
const STEP = 1 / 120;
const PULL = 900;
const WEIGHT = 15;
const LOSS = 2.5;
// The surface is seen a little from above: this much further up at the far side.
const DEPTH = 2.4;

/** What is in a large pot: it runs in, settles, ripples under the pointer and moves when money goes in or out. */
export function PotLiquid({ pot, place }: { pot: Pick<Pot, "balance" | "goal">; place: number }) {
  const { full, pale, line } = potColours(place);
  const level = potLevel(pot);
  const box = useRef<HTMLSpanElement>(null);
  const near = useRef<SVGPathElement>(null);
  const far = useRef<SVGPathElement>(null);
  const moveTo = useRef<(level: number) => void>(null);

  useLayoutEffect(() => {
    if (!box.current || calm()) return;
    const pool = box.current;
    const h = Array.from({ length: N }, (_, i) => 9 * (i / (N - 1) - 0.5) + 2.4 * Math.cos((i / N) * 9));
    const v = new Array<number>(N).fill(0);
    let [at, speed, target] = [0, 0, level];
    let [frame, last, left] = [0, 0, 0];

    const step = () => {
      speed += (30 * (target - at) - 9.5 * speed) * STEP;
      at += speed * STEP;
      for (let i = 0; i < N; i++) {
        const [a, b] = [h[Math.max(0, i - 1)], h[Math.min(N - 1, i + 1)]];
        v[i] += (PULL * (a + b - 2 * h[i]) - WEIGHT * h[i] - LOSS * v[i]) * STEP;
      }
      let mean = 0;
      for (let i = 0; i < N; i++) mean += (h[i] += v[i] * STEP) / N;
      for (let i = 0; i < N; i++) h[i] -= mean;
    };
    const draw = () => {
      near.current?.setAttribute("d", surface(at, h, 1));
      far.current?.setAttribute("d", surface(at, h, -1));
    };
    const run = (now: number) => {
      left += Math.min(0.05, (now - last) / 1000);
      last = now;
      for (; left >= STEP; left -= STEP) step();
      const still = Math.abs(target - at) < 0.05 && Math.abs(speed) < 0.2 && h.every((x, i) => Math.abs(x) < 0.06 && Math.abs(v[i]) < 0.5);
      if (still) {
        h.fill(0);
        at = target;
      }
      draw();
      frame = still ? 0 : requestAnimationFrame(run);
    };
    const wake = (after = 0) => {
      if (frame) return;
      last = performance.now() + after;
      frame = requestAnimationFrame(function wait(now) {
        if (now < last) frame = requestAnimationFrame(wait);
        else run(now);
      });
    };

    const stir = (event: PointerEvent) => {
      if (event.pointerType !== "mouse" || !event.movementX) return;
      const edge = pool.getBoundingClientRect();
      const i = Math.round(((event.clientX - edge.left) / edge.width) * (N - 1));
      const push = Math.max(-26, Math.min(26, event.movementX * 1.5));
      for (let k = 1; k < 4; k++) {
        if (i + k < N) v[i + k] += push / k;
        if (i - k >= 0) v[i - k] -= push / k;
      }
      wake();
    };
    moveTo.current = (next) => {
      if (next === target) return;
      for (let i = 0; i < N; i++) v[i] += (next > target ? -1 : 1) * 46 * Math.exp(-(((i - N / 2) / 3) ** 2));
      target = next;
      wake();
    };
    // The whole tile is stirred, not only the liquid.
    const tile = pool.parentElement!;
    tile.addEventListener("pointermove", stir);
    draw();
    wake(place * 90);
    return () => {
      tile.removeEventListener("pointermove", stir);
      cancelAnimationFrame(frame);
      moveTo.current = null;
    };
    // What is in it when it is first seen; later changes come through moveTo.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => moveTo.current?.(level), [level]);

  const flat = new Array<number>(N).fill(0);
  return (
    <span ref={box} aria-hidden className="absolute inset-0 overflow-hidden rounded-[inherit]" style={{ background: pale, boxShadow: `inset 0 0 0 1px ${line}` }}>
      <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="absolute inset-0 size-full">
        <path ref={far} d={surface(level, flat, -1)} fill={`color-mix(in srgb, ${full} 62%, white)`} />
        <path ref={near} d={surface(level, flat, 1)} fill={full} />
      </svg>
    </span>
  );
}

// Everything under the near (1) or far (-1) edge of the surface, as one smooth line through the columns. Empty is empty, and a
// full pot has no surface to see.
function surface(level: number, h: readonly number[], side: 1 | -1) {
  const open = Math.min(1, level / 6, Math.max(0, 100 - level) / 4);
  const points = h.map((x, i) => {
    const t = i / (N - 1);
    return [t * 100, 100 - level - (side === 1 ? x : x * 0.8) + side * DEPTH * open * (side === 1 ? 0.5 : 1) * Math.sin(Math.PI * t)] as const;
  });
  let d = `M0 ${points[0][1].toFixed(2)}`;
  for (let i = 0; i < N - 1; i++) {
    const [[x1, y1], [x2, y2]] = [points[i], points[i + 1]];
    d += `Q${x1.toFixed(2)} ${y1.toFixed(2)} ${((x1 + x2) / 2).toFixed(2)} ${((y1 + y2) / 2).toFixed(2)}`;
  }
  return `${d}L100 ${points[N - 1][1].toFixed(2)}V101H0Z`;
}
