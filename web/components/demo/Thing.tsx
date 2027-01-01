"use client";

import { useCallback, useEffect, useRef } from "react";
import type { Act } from "@/lib/demo/path";
import { calm } from "@/lib/motion/calm";
import { cn } from "@/lib/utils";

// Each of the four things to do has an object, made in 3D (design/paying/demos.py) with its moving part as a picture of its own.
// Where the parts sit in the frame is what design/paying/cut.py printed: left, top, width and height in per cent. The moving part
// has its shadow in its picture, which is larger than the part itself: `around` says where the picture sits, in per cent of the part.
type Box = readonly [number, number, number, number];
type Part = { file: string; size: readonly [number, number]; at: Box };
const PARTS: Record<Act, { base: Part; over?: Part; part?: Part & { around: Box } }> = {
  pay: {
    base: { file: "reader", size: [482, 408], at: [6.45, 39.61, 63.42, 53.68] },
    over: { file: "reader-paid", size: [150, 108], at: [33.82, 39.61, 19.74, 14.21] },
    part: { file: "card", size: [529, 384], at: [37.89, 6.97, 54.61, 34.47], around: [-13.98, -7.25, 127.47, 146.56] },
  },
  rush: {
    base: { file: "spike", size: [684, 657], at: [5.92, 9.74, 90, 86.45] },
    part: { file: "slip", size: [419, 311], at: [34.08, 4.34, 44.08, 24.47], around: [-16.72, -9.68, 125.07, 167.2] },
  },
  cheat: {
    base: { file: "book", size: [702, 567], at: [1.71, 20.13, 92.37, 74.61] },
    part: { file: "lock", size: [360, 336], at: [47.5, 33.68, 30.13, 27.24], around: [-28.38, -11.11, 157.21, 162.32] },
  },
  move: { base: { file: "shop", size: [697, 637], at: [4.47, 12.89, 91.71, 83.82] } },
};
const placed = ([left, top, width, height]: Box) => ({ left: `${left}%`, top: `${top}%`, width: `${width}%`, height: `${height}%` });

const OUT = "cubic-bezier(0.22, 1, 0.36, 1)";
const DROP = "cubic-bezier(0.5, 0, 0.9, 0.5)";

type Parts = { base: HTMLElement; over: HTMLElement | null; part: HTMLElement | null };
const PLAYS: Record<Act, (parts: Parts) => void> = {
  // The card comes down on the reader, and the reader has its tick until the card is back.
  pay: ({ over, part }) => {
    part?.animate(
      [
        { transform: "none", easing: "cubic-bezier(0.6, 0, 0.2, 1)" },
        { transform: "translate(-34%, 38%) rotate(-7deg) scale(0.94)", offset: 0.28, easing: OUT },
        { transform: "translate(-33%, 33%) rotate(-6deg) scale(0.95)", offset: 0.5, easing: "cubic-bezier(0.5, 0, 0.1, 1)" },
        { transform: "none" },
      ],
      { duration: 1900 },
    );
    over?.animate([{ opacity: 0 }, { opacity: 0, offset: 0.19 }, { opacity: 1, offset: 0.21 }, { opacity: 1, offset: 0.93 }, { opacity: 0 }], { duration: 2900 });
  },
  // Receipt after receipt goes onto the spike.
  rush: ({ base, part }) => {
    if (!part) return;
    const many = 7;
    for (let i = 0; i < many; i++) {
      const last = i === many - 1;
      const slip = last ? part : (part.cloneNode(true) as HTMLElement);
      const turn = ((i * 47) % 50) - 25;
      if (!last) part.after(slip);
      slip
        .animate(
          [
            { transform: `translate(${turn * 0.9}%, -95%) rotate(${turn}deg)`, opacity: 0 },
            { transform: `translate(${turn * 0.5}%, -62%) rotate(${turn * 0.7}deg)`, opacity: 1, offset: 0.25, easing: DROP },
            last ? { transform: "none", opacity: 1 } : { transform: `translate(0, 58%) rotate(${turn * 0.4}deg)`, opacity: 1, offset: 0.94 },
            ...(last ? [] : [{ transform: `translate(0, 60%) rotate(${turn * 0.4}deg)`, opacity: 0 }]),
          ],
          { duration: 430, delay: i * 130, fill: "backwards" },
        )
        .finished.finally(() => !last && slip.remove());
    }
    base.animate([{ transform: "scaleY(1)" }, { transform: "scaleY(0.985)" }, { transform: "scaleY(1)" }], { duration: 130, delay: 400, iterations: many - 1 });
  },
  // Somebody pulls at the lock. It holds.
  cheat: ({ base, part }) => {
    const pull = [0, -9, 8, -6, 4, -2, 0].map((turn, i) => ({ transform: `translateY(${i % 6 ? -3 : 0}%) rotate(${turn}deg)` }));
    part?.animate(pull, { duration: 620, easing: "ease-in-out" });
    base.animate([{ transform: "none" }, { transform: "translate(0.6%, -0.5%)" }, { transform: "translate(-0.5%, 0)" }, { transform: "none" }], { duration: 420, delay: 60 });
  },
  // The whole shop rolls away, and arrives.
  move: ({ base }) => {
    base.animate(
      [
        { transform: "none", easing: "cubic-bezier(0.6, 0, 0.9, 0.5)" },
        { transform: "translateX(145%) rotate(-3deg)", offset: 0.42 },
        { transform: "translateX(-150%) rotate(-3deg)", offset: 0.421, easing: "cubic-bezier(0.1, 0.7, 0.3, 1)" },
        { transform: "translateX(1.5%) rotate(1.6deg)", offset: 0.88, easing: "ease-out" },
        { transform: "none" },
      ],
      { duration: 1750 },
    );
  },
};

const LASTS: Record<Act, number> = { pay: 2900, rush: 1300, cheat: 700, move: 1750 };

// Decoration: the words beside it say the same. It plays once when it is first seen, again when the pointer comes to the tile it
// is on, and when `go` changes (somebody pressed the button on its page).
export function Thing({ act, go = 0, className }: { act: Act; go?: number; className?: string }) {
  const box = useRef<HTMLSpanElement>(null);
  const until = useRef(0);
  const { base, over, part } = PARTS[act];

  const play = useCallback(() => {
    const here = box.current;
    if (!here || calm() || performance.now() < until.current) return;
    until.current = performance.now() + LASTS[act];
    const find = (name: string) => here.querySelector<HTMLElement>(`[data-part="${name}"]`);
    const on = find("base");
    if (on) PLAYS[act]({ base: on, over: find("over"), part: find("part") });
  }, [act]);

  useEffect(() => {
    const here = box.current;
    if (!here) return;
    const tile = here.closest("a") ?? here;
    let first = 0;
    const seen = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        seen.disconnect();
        first = window.setTimeout(play, 900 + ["pay", "rush", "cheat", "move"].indexOf(act) * 420);
      },
      { threshold: 0.6 },
    );
    seen.observe(here);
    const near = (event: PointerEvent) => event.pointerType === "mouse" && play();
    tile.addEventListener("pointerenter", near);
    return () => {
      clearTimeout(first);
      seen.disconnect();
      tile.removeEventListener("pointerenter", near);
    };
  }, [act, play]);

  useEffect(() => {
    if (!go) return;
    until.current = 0;
    play();
  }, [go, play]);

  return (
    <span ref={box} aria-hidden className={cn("watches thing relative block aspect-square select-none", className)}>
      <Picture {...base} name="base" />
      {over && <Picture {...over} name="over" />}
      {part && (
        <span data-part="part" style={placed(part.at)}>
          <Picture {...part} at={part.around} />
        </span>
      )}
    </span>
  );
}

function Picture({ file, at, size: [width, height], name }: Part & { name?: string }) {
  // eslint-disable-next-line @next/next/no-img-element -- small, in its one size, and moved by script
  return <img src={`/art/demo/${file}.webp`} width={width} height={height} alt="" data-part={name} draggable={false} decoding="async" className="max-w-none" style={placed(at)} />;
}
