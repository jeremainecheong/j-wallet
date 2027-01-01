"use client";

import { useEffect, useRef } from "react";
import { cellOf, isBroken, loadAt, needs, visits, type Run } from "@/lib/demo/cells";
import { BROKEN, MONEY, SAGE } from "@/lib/demo/ink";
import { ranAt, shownAt, type Stretch } from "@/lib/demo/move";

// How long a customer is seen on the way in, and their money from there to the shop.
const WALK = 380;
const PAY = 340;
const ACROSS = 4; // shops side by side in a cell

const ease = (t: number) => t * t * (3 - 2 * t);
const mix = (a: number, b: number, t: number) => a + (b - a) * t;
const part = (now: number, from: number, to: number) => Math.max(0, Math.min(1, (now - from) / (to - from)));

// Three cells with shops in them, and everybody who pays there. Drawn for one moment of the film at a time, so it can be dragged back and
// forth. film gives that moment.
export function Stage({ run, parts, film }: { run: Run; parts: Stretch[]; film: { readonly current: number } }) {
  const box = useRef<HTMLDivElement>(null);
  const paper = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const [around, canvas] = [box.current!, paper.current!];
    const pen = canvas.getContext("2d")!;
    const people = visits(run).map((visit, i) => ({
      ...visit,
      from: shownAt(parts, visit.asked),
      until: shownAt(parts, visit.told),
      // Where they stand while they wait: at the cell the shop was in when they came.
      door: cellOf(run, visit.shop, visit.asked),
      needs: needs(run, visit),
      sway: ((i * 0.618034) % 1) - 0.5,
    }));
    const moves = (run.moves ?? []).map((move) => ({ ...move, from: shownAt(parts, move.at - move.closed), until: shownAt(parts, move.at) }));

    // Every shop has a place in its cell, and one kept free wherever it goes.
    const seats = run.cells.map(() => 0);
    const place = run.shops.map(({ cell }) => ({ cell: run.cells.indexOf(cell), seat: seats[run.cells.indexOf(cell)]++ }));
    const next = new Map(moves.map(({ shop, to }) => [shop, { cell: run.cells.indexOf(to), seat: seats[run.cells.indexOf(to)]++ }]));
    const rows = Math.ceil(Math.max(...seats) / ACROSS);
    let [w, h, frame, drawn] = [0, 0, 0, -1];

    const draw = (now: number) => {
      const small = w < 560;
      const ms = ranAt(parts, now);
      const gap = small ? 8 : 20;
      const wide = (w - gap * 4) / 3;
      const [top, bottom] = [small ? 52 : 64, h * 0.6];
      const left = (cell: number) => gap + cell * (wide + gap);
      const line = bottom + (small ? 22 : 30);
      const step = Math.min(wide / (ACROSS + 0.4), (bottom - top) / (rows + 0.2), 62);
      const radius = step * 0.3;
      const dark = isBroken(run, ms);
      const at = ({ cell, seat }: { cell: number; seat: number }) => {
        const [row, column] = [Math.floor(seat / ACROSS), seat % ACROSS];
        return { x: left(cell) + wide / 2 + (column - (ACROSS - 1) / 2) * step, y: (top + bottom) / 2 + (row - (rows - 1) / 2) * step };
      };
      const spot = (shop: number) => {
        const home = at(place[shop]);
        const move = moves.find((one) => one.shop === shop);
        if (!move || now < move.from) return home;
        const [there, t] = [at(next.get(shop)!), ease(part(now, move.from, move.until))];
        return { x: mix(home.x, there.x, t), y: mix(home.y, there.y, t) - Math.sin(Math.PI * t) * step };
      };
      const dot = (x: number, y: number, size: number, light: number, hollow = false) => {
        pen.beginPath();
        pen.arc(x, y, size, 0, Math.PI * 2);
        pen.fillStyle = pen.strokeStyle = `rgba(${MONEY},${light})`;
        pen.lineWidth = 1.2;
        if (hollow) pen.stroke();
        else pen.fill();
      };
      pen.clearRect(0, 0, w, h);

      run.cells.forEach((_, cell) => {
        const off = dark && cell === 0;
        const load = loadAt(run, cell, ms);
        pen.beginPath();
        pen.roundRect(left(cell), top - 8, wide, bottom - top + 16, small ? 12 : 18);
        pen.fillStyle = `rgba(${SAGE},${off ? 0 : 0.045 + (load > 0.7 ? 0.08 : 0)})`;
        pen.fill();
        pen.setLineDash(off ? [4, 6] : []);
        pen.strokeStyle = off ? `rgb(${BROKEN})` : `rgba(${SAGE},0.45)`;
        pen.lineWidth = 1;
        pen.stroke();
        pen.setLineDash([]);
      });

      const glow = run.shops.map(() => 0);
      const queue = run.cells.map(() => 0);
      const most = Math.max(5, Math.floor(wide / (small ? 7.5 : 10)) - 1);
      const size = small ? 2.2 : 3;
      for (const { from, until, shop, door, needs: what, sway } of people) {
        if (now < from - WALK || now > until + PAY) continue;
        const middle = left(door) + wide / 2;
        const light = what === "nothing" ? 0.6 : 1;
        const hollow = what === "wallet" && run.mode === "break";
        if (now < from) {
          const t = ease(part(now, from - WALK, from));
          dot(middle + sway * wide * 0.8, mix(h + 6, line, t), size, light * t, hollow);
        } else if (now < until) {
          // Whoever has to wait stands in rows below the cell.
          const spotInLine = queue[door]++;
          const [row, seat] = [Math.floor(spotInLine / most), spotInLine % most];
          dot(middle + (seat % 2 ? 1 : -1) * Math.ceil(seat / 2) * size * 3.2, line + row * size * 3.4, size, light, hollow);
        } else {
          const [goal, t] = [spot(shop), part(now, until, until + PAY)];
          dot(mix(middle + sway * wide * 0.4, goal.x, ease(t)), mix(line, goal.y, ease(t)), size, light * (1 - t * 0.5), hollow);
          glow[shop] = Math.max(glow[shop], Math.sin(Math.PI * t));
        }
      }
      run.shops.forEach((_, shop) => {
        const { x, y } = spot(shop);
        const off = dark && place[shop].cell === 0;
        const own = place[shop].cell === 0;
        pen.beginPath();
        pen.arc(x, y, radius, 0, Math.PI * 2);
        pen.fillStyle = off ? `rgba(${SAGE},0.05)` : `rgba(${SAGE},${(own ? 0.62 : 0.2) + glow[shop] * 0.3})`;
        pen.fill();
        pen.strokeStyle = `rgba(${SAGE},${off ? 0.25 : 0.7})`;
        pen.lineWidth = 1;
        pen.stroke();
      });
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
  }, [run, parts, film]);

  return (
    <div ref={box} className="relative h-[24rem] w-full overflow-clip sm:h-[28rem]">
      <canvas ref={paper} aria-hidden className="absolute inset-0 size-full" />
    </div>
  );
}
