"use client";

import { useEffect, useRef } from "react";
import { ShopMark } from "@/components/brand/ShopMark";
import { cn } from "@/lib/utils";
import { MONEY, SAGE } from "@/lib/demo/ink";
import { openOn, ranAt, shownAt, type Payment, type Recording, type Stretch } from "@/lib/demo/move";

// How long a payment is seen on its way to the shop and from there to the books. The wait in between is the real one.
const WALK = 420;
const DROP = 320;
// A change on its way to the copy.
const HOP = 480;

const HOME = 0.3;
const SECOND = 0.78;
const NEXT_DOOR = 0.12;
const AT_HOME = 0.4;

const ease = (t: number) => t * t * (3 - 2 * t);
const mix = (a: number, b: number, t: number) => a + (b - a) * t;

type Dot = { payment: Payment; asked: number; told: number; sway: number };

// Two databases, a shop under one of them, and everybody who pays there. Drawn for one moment of the film at a time, so it can be dragged
// back and forth. film gives that moment.
export function Stage({ run, all, parts, film, className }: { run: Recording; all: Payment[]; parts: Stretch[]; film: { readonly current: number }; className?: string }) {
  const box = useRef<HTMLDivElement>(null);
  const paper = useRef<HTMLCanvasElement>(null);
  const shop = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const [around, canvas, coin] = [box.current!, paper.current!, shop.current!];
    const pen = canvas.getContext("2d")!;
    const dots: Dot[] = all.map((payment, i) => ({ payment, asked: shownAt(parts, payment.asked), told: shownAt(parts, payment.told), sway: ((i * 0.618034) % 1) - 0.5 }));
    const { copy, switches } = run;
    const copied = { from: shownAt(parts, copy.from), to: shownAt(parts, copy.to) };
    const moves = switches.map(({ to, closed, for: ms }) => ({ to, from: shownAt(parts, closed), until: shownAt(parts, closed + ms) }));
    let [w, h, frame, drawn] = [0, 0, 0, -1];

    // Where the shop's door is: it walks over while it is closed.
    const door = (now: number) => {
      let x = AT_HOME;
      for (const { to, from, until } of moves) {
        if (now < from) break;
        const there = to === "second" ? SECOND : AT_HOME;
        x = mix(x, there, ease(Math.min(1, (now - from) / (until - from))));
      }
      return x * w;
    };
    const dot = (x: number, y: number, size: number, light: number) => {
      pen.beginPath();
      pen.arc(x, y, size, 0, Math.PI * 2);
      pen.fillStyle = `rgba(${MONEY},${light})`;
      pen.fill();
    };

    const draw = (now: number) => {
      const small = w < 560;
      const [top, bottom] = [h * 0.17, h * 0.42];
      const [wide, flat] = [Math.min(w * 0.13, 92), Math.min(w * 0.13, 92) * 0.3];
      const doorY = h * 0.66;
      const lineY = doorY + (small ? 34 : 44);
      pen.clearRect(0, 0, w, h);
      pen.lineWidth = 1;

      const stack = (x: number, full: number, open: boolean) => {
        const line = `rgba(${SAGE},${open ? 0.95 : 0.4})`;
        const level = mix(bottom, top, full);
        if (full > 0) {
          pen.beginPath();
          pen.ellipse(x, bottom, wide, flat, 0, 0, Math.PI);
          pen.lineTo(x - wide, level);
          pen.ellipse(x, level, wide, flat, 0, Math.PI, 0, true);
          pen.closePath();
          const ink = pen.createLinearGradient(x - wide, 0, x + wide, 0);
          ink.addColorStop(0, `rgba(${SAGE},${open ? 0.3 : 0.14})`);
          ink.addColorStop(1, `rgba(${SAGE},${open ? 0.08 : 0.04})`);
          pen.fillStyle = ink;
          pen.fill();
        }
        pen.strokeStyle = line;
        pen.beginPath();
        pen.ellipse(x, top, wide, flat, 0, 0, Math.PI * 2);
        pen.stroke();
        for (const y of [mix(top, bottom, 1 / 3), mix(top, bottom, 2 / 3), bottom]) {
          pen.beginPath();
          pen.ellipse(x, y, wide, flat, 0, 0, Math.PI);
          pen.stroke();
        }
        pen.beginPath();
        pen.moveTo(x - wide, top);
        pen.lineTo(x - wide, bottom);
        pen.moveTo(x + wide, top);
        pen.lineTo(x + wide, bottom);
        pen.stroke();
      };
      const side = openOn(switches, ranAt(parts, now));
      const full = Math.max(0, Math.min(1, (now - copied.from) / (copied.to - copied.from)));
      // Home always has next door's books, so it never looks shut.
      stack(HOME * w, 1, side !== "second");
      stack(SECOND * w, full, side === "second");

      // From one database to the other, over the top.
      const over = (from: number, to: number, t: number) => ({ x: mix(from, to, t), y: mix(top, h * 0.035, Math.sin(Math.PI * t)) });
      if (full > 0 && full < 1)
        for (let i = 0; i < 26; i++) {
          const t = (i / 26 + now / 2600) % 1;
          const { x, y } = over(HOME * w, SECOND * w, t);
          dot(x, y + Math.sin(i * 7) * 5, 1.4, 0.7 * Math.sin(Math.PI * t));
        }

      const here = door(now);
      const shut = side === null;
      let queue = 0;
      for (const { payment, asked, told, sway } of dots) {
        if (now < asked - WALK || now > told + DROP + HOP) continue;
        const goal = payment.busy ? here : NEXT_DOOR * w;
        const light = payment.busy ? 1 : 0.5;
        const size = small ? 2.4 : 3;
        if (now < asked) {
          const t = ease((now - asked + WALK) / WALK);
          dot(mix(goal + sway * w * 0.22, goal, t), mix(h + 6, lineY, t), size, light * t);
        } else if (now < told) {
          // Who has to wait stands in rows before the door.
          const place = payment.busy ? queue++ : 0;
          const [row, seat] = [Math.floor(place / 7), place % 7];
          dot(goal + (seat % 2 ? 1 : -1) * Math.ceil(seat / 2) * (size * 3.2), lineY + row * size * 3.4, size, light);
        } else {
          const books = (payment.side === "home" ? HOME : SECOND) * w;
          const t = (now - told) / DROP;
          if (t < 1) dot(mix(goal, books, ease(t)), mix(doorY - 26, bottom + flat * 0.4, ease(t)), size, light * (1 - t * 0.4));
          else if (payment.busy && now > copied.to) {
            const other = (payment.side === "home" ? SECOND : HOME) * w;
            const { x, y } = over(books, other, (now - told - DROP) / HOP);
            dot(x, y, size * 0.7, 0.75);
          }
        }
      }
      // The door itself.
      if (shut) {
        pen.beginPath();
        pen.moveTo(here - 36, lineY - 9);
        pen.lineTo(here + 36, lineY - 9);
        pen.strokeStyle = "rgba(255,255,255,0.95)";
        pen.lineWidth = 2.5;
        pen.stroke();
      }
      coin.dataset.at = here > w / 2 ? "right" : "left";
      coin.style.transform = `translate(${here}px, ${doorY}px) translate(-50%, -50%)`;
    };

    const tick = () => {
      frame = requestAnimationFrame(tick);
      if (film.current === drawn || w === 0) return;
      drawn = film.current;
      draw(drawn);
    };
    const fit = () => {
      [w, h] = [around.clientWidth, around.clientHeight];
      const density = Math.min(window.devicePixelRatio || 1, 2);
      [canvas.width, canvas.height] = [Math.round(w * density), Math.round(h * density)];
      pen.setTransform(density, 0, 0, density, 0, 0);
      drawn = -1;
    };
    const watcher = new ResizeObserver(fit);
    watcher.observe(around);
    frame = requestAnimationFrame(tick);
    return () => {
      watcher.disconnect();
      cancelAnimationFrame(frame);
    };
  }, [run, all, parts, film]);

  return (
    <div ref={box} className={cn("@container relative h-[24rem] w-full overflow-clip sm:h-[30rem]", className)}>
      <canvas ref={paper} aria-hidden className="absolute inset-0 size-full" />
      {/* In the middle band of each stack, where no payment passes. */}
      {[
        { name: "Database A", x: HOME },
        { name: "Database B", x: SECOND },
      ].map(({ name, x }) => (
        <p key={name} className="absolute -translate-x-1/2 -translate-y-1/2 text-[0.7rem] whitespace-nowrap sm:text-sm" style={{ left: `${x * 100}%`, top: "calc(29.5% + min(3.9cqw, 1.72rem))" }}>
          {name}
        </p>
      ))}
      <div className="absolute top-[66%] -translate-x-1/2 -translate-y-1/2 opacity-60" style={{ left: `${NEXT_DOOR * 100}%` }}>
        <ShopMark name="Northside Books" className="size-8 text-xs sm:size-10 sm:text-sm" />
        <p className="text-vault-muted absolute top-1/2 left-full ml-2 -translate-y-1/2 text-xs whitespace-nowrap max-sm:hidden">Next door</p>
      </div>
      <div ref={shop} className="group absolute top-0 left-0">
        <ShopMark name="Fern & Field" className="size-11 text-base shadow-[0_0_0_1.5px_#b9c8b1] sm:size-14 sm:text-xl" />
        <p className="absolute top-1/2 left-full ml-3 -translate-y-1/2 text-xs whitespace-nowrap max-sm:group-data-[at=right]:right-full max-sm:group-data-[at=right]:left-auto max-sm:group-data-[at=right]:mr-3 max-sm:group-data-[at=right]:ml-0 sm:text-sm">The shop</p>
      </div>
    </div>
  );
}
