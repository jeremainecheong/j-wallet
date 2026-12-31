"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";
import { OPENING } from "./opening";
import type { Metal } from "./metal";

const TURN = 6_000;
const still = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;
const easeOut = (t: number) => 1 - (1 - Math.min(1, t)) ** 4;

// A struck coin that turns by itself, from one shop's to the next, until a name is typed: then it is struck with that name and
// stays. It leans toward the pointer. A picture of its first moment stands there from the start, and stays when there is no
// WebGL. Decoration: the name is always next to it in text.
export function LiveCoin({ names, name, className }: { names: readonly string[]; name: string; className?: string }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const wanted = useRef({ name, at: 0 });
  const [live, setLive] = useState(false);

  useEffect(() => {
    if (wanted.current.name !== name) wanted.current = { name, at: performance.now() };
  }, [name]);

  useEffect(() => {
    const el = canvas.current!;
    let coin: Metal | null = null;
    let frame = 0;
    let gone = false;
    let seen = true;
    let struck = names[0];
    let clock = 0; // stands still while the coin is out of sight
    let before = 0;
    const lean = { x: 0, y: 0 };
    const pull = { x: 0, y: 0 };
    let settled = 0;

    const draw = (now: number) => {
      frame = 0;
      if (!coin || gone) return;
      const step = Math.min(50, now - before);
      before = now;
      clock += step;
      const { name: typed, at } = wanted.current;
      let turn: number;
      let next: string;
      if (typed) {
        // Struck: one quick swing that comes to rest, then it only breathes.
        next = typed;
        const rest = at ? easeOut((now - at) / 1_400) : 1;
        turn = OPENING.turn * (1 - rest) * 2.2 + 0.2 * Math.sin(clock / 1_900);
        settled = clock;
      } else {
        const t = (clock - settled) / TURN + OPENING.at;
        const u = (t % 1) * 2 - 1;
        next = names[Math.floor(t) % names.length];
        turn = (Math.PI / 2) * (0.3 * u + 0.7 * u ** 5);
      }
      if (next !== struck) coin.strike((struck = next));
      lean.x += (pull.x - lean.x) * 0.06;
      lean.y += (pull.y - lean.y) * 0.06;
      coin.draw({ nod: OPENING.nod + lean.y * 0.22, turn: turn + lean.x * 0.3 });
      if (seen && !document.hidden && !still()) frame = requestAnimationFrame(draw);
    };
    const wake = () => {
      if (frame || !coin || !seen || document.hidden) return;
      before = performance.now();
      frame = requestAnimationFrame(draw);
    };
    const fit = () => {
      // At least twice the size it is shown: the cuts are finer than a pixel of most screens.
      const size = Math.round(el.clientWidth * Math.max(2, Math.min(2.5, window.devicePixelRatio)));
      coin?.resize(Math.min(1_300, size));
      wake();
    };
    const lit = (event: PointerEvent) => {
      if (event.pointerType !== "mouse") return;
      const box = el.getBoundingClientRect();
      pull.x = Math.max(-1, Math.min(1, (event.clientX - box.left - box.width / 2) / (window.innerWidth / 2)));
      pull.y = Math.max(-1, Math.min(1, (event.clientY - box.top - box.height / 2) / (window.innerHeight / 2)));
    };
    const watch = new IntersectionObserver(([entry]) => {
      seen = entry.isIntersecting;
      wake();
    });
    const sizes = new ResizeObserver(fit);

    // After the page is up: the picture covers until then.
    const start = async () => {
      const [{ metal }] = await Promise.all([import("./metal"), document.fonts.ready]);
      if (gone) return;
      coin = metal(el, { name: struck, detail: 1536, font: getComputedStyle(el).fontFamily });
      if (!coin) return;
      watch.observe(el);
      sizes.observe(el);
      fit();
      requestAnimationFrame(() => setLive(true));
    };
    const soon = window.requestIdleCallback ?? ((run: () => void) => window.setTimeout(run, 200));
    soon(() => void start().catch(() => {}));
    window.addEventListener("pointermove", lit, { passive: true });
    document.addEventListener("visibilitychange", wake);
    el.addEventListener("jwallet:strike", wake);
    return () => {
      gone = true;
      cancelAnimationFrame(frame);
      watch.disconnect();
      sizes.disconnect();
      window.removeEventListener("pointermove", lit);
      document.removeEventListener("visibilitychange", wake);
      el.removeEventListener("jwallet:strike", wake);
      coin?.stop();
    };
  }, [names]);

  // Without motion nothing draws by itself, so a new name has to ask.
  useEffect(() => void canvas.current?.dispatchEvent(new Event("jwallet:strike")), [name]);

  return (
    <div aria-hidden className={cn("relative aspect-square", className)}>
      <span className="absolute inset-x-[16%] -bottom-[3%] h-[7%] rounded-[50%] bg-black/25 blur-2xl dark:hidden" />
      <Image src="/art/coin.webp" alt="" width={1200} height={1200} priority sizes="(min-width: 1024px) 560px, 88vw" className={cn("relative size-full", live && "invisible")} />
      <canvas ref={canvas} className={cn("absolute inset-0 size-full", !live && "opacity-0")} />
    </div>
  );
}
