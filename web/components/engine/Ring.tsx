"use client";

import { useEffect, useRef } from "react";
import { Coin } from "@/components/brand/Coin";
import { along, bend, over, seat, type Answer, type Burst } from "@/lib/demo/burst";
import { MONEY, SAGE } from "@/lib/demo/ink";
import { usd } from "@/components/demo/LiveFeed";
import { cn } from "@/lib/utils";

// How far behind the server the picture runs, so that payments leave at the pace they really had, not in the clumps
// they arrive in.
const BEHIND = 450;
const FLIGHT = 520;
const TAIL = 0.3;
// The canvas is a little larger than the ring, whose radius is this share of its side.
const RADIUS = 0.425;

type Flight = { answer: Answer; left: number };

// Everybody in a circle, and every payment a line between two of them. Lines stay, so a burst engraves its own rosette.
// Each line is one real payment, drawn when its answer came.
export function Ring({ names, burst, total }: { names: string[]; burst: Burst | null; total: number }) {
  const box = useRef<HTMLDivElement>(null);
  const woven = useRef<HTMLCanvasElement>(null);
  const live = useRef<HTMLCanvasElement>(null);
  const latest = useRef(burst);
  const people = names.length;

  useEffect(() => {
    latest.current = burst;
  }, [burst]);

  useEffect(() => {
    const [around, below, above] = [box.current!, woven.current!, live.current!];
    const [cloth, air] = [below.getContext("2d")!, above.getContext("2d")!];
    const still = window.matchMedia("(prefers-reduced-motion: reduce)");
    let side = 0;
    let frame = 0;
    let id: string | null = null;
    let drawn = 0;
    let started = 0;
    let flights: Flight[] = [];

    const curve = ({ from, to, number }: Answer) => {
      const radius = side * RADIUS;
      const sway = (((number * 0.618034) % 1) - 0.5) * 0.14;
      return [seat(from, people, radius), bend(from, to, people, radius, sway), seat(to, people, radius)] as const;
    };
    // Finer lines when there are more of them.
    const weave = (answer: Answer, size: number) => {
      const [a, c, b] = curve(answer);
      cloth.beginPath();
      cloth.moveTo(a.x, a.y);
      if (answer.result === "paid") {
        cloth.quadraticCurveTo(c.x, c.y, b.x, b.y);
        cloth.setLineDash([]);
        cloth.strokeStyle = `rgba(${SAGE},${size > 300 ? 0.26 : size > 150 ? 0.36 : 0.5})`;
      } else {
        // Turned away: a broken line that stops short.
        for (let t = 0.05; t <= 0.4; t += 0.05) {
          const p = along(a, c, b, t);
          cloth.lineTo(p.x, p.y);
        }
        cloth.setLineDash([1.5, 5]);
        cloth.strokeStyle = "rgba(255,255,255,0.3)";
      }
      cloth.lineWidth = 0.7;
      cloth.stroke();
    };
    const clear = (context: CanvasRenderingContext2D) => context.clearRect(-side, -side, side * 2, side * 2);

    const fly = (now: number) => {
      clear(air);
      flights = flights.filter(({ answer, left }) => {
        const t = (now - left) / FLIGHT;
        if (t < 0) return true;
        const [a, c, b] = curve(answer);
        const paid = answer.result === "paid";
        const end = Math.min(t, paid ? 1 : 0.4);
        const start = Math.max(0, t - TAIL);
        if (start < end) {
          for (let i = 0; i < 8; i++) {
            const [from, to] = [start + ((end - start) * i) / 8, start + ((end - start) * (i + 1)) / 8];
            const [p, q] = [along(a, c, b, from), along(a, c, b, to)];
            air.beginPath();
            air.moveTo(p.x, p.y);
            air.lineTo(q.x, q.y);
            air.strokeStyle = `rgba(${MONEY},${((i + 1) / 8) * (paid ? 0.95 : 0.4)})`;
            air.lineWidth = 1 + (i / 8) * 1.4;
            air.stroke();
          }
        }
        // The same payment sent again arrives as an empty ring: it changes nothing.
        if (answer.copies > 1 && t > 0.9) {
          const age = Math.min(1, (t - 0.9) / 0.7);
          air.beginPath();
          air.arc(b.x, b.y, side * (0.035 + age * 0.035), 0, Math.PI * 2);
          air.strokeStyle = `rgba(${MONEY},${0.7 * (1 - age)})`;
          air.lineWidth = 1.5;
          air.stroke();
        }
        return t < (answer.copies > 1 ? 1.6 : 1 + TAIL);
      });
    };

    const tick = (now: number) => {
      frame = requestAnimationFrame(tick);
      const shown = latest.current;
      if (!shown || side === 0) return;
      if (shown.id !== id) {
        id = shown.id;
        drawn = 0;
        flights = [];
        clear(cloth);
        clear(air);
        // One that was already over, or under way, when the page opened is simply there.
        started = over(shown) ? -Infinity : now - shown.elapsed + BEHIND;
        if (shown.elapsed > 1500) for (; drawn < shown.answers.length; drawn++) weave(shown.answers[drawn], shown.size);
      }
      const head = now - started;
      while (drawn < shown.answers.length && shown.answers[drawn].at <= head) {
        const answer = shown.answers[drawn++];
        weave(answer, shown.size);
        if (started > -Infinity && !still.matches) flights.push({ answer, left: started + answer.at });
      }
      if (flights.length > 0) fly(now);
    };

    const fit = () => {
      side = around.clientWidth;
      const density = Math.min(window.devicePixelRatio || 1, 2);
      for (const canvas of [below, above]) {
        canvas.width = canvas.height = Math.round(side * density);
        canvas.getContext("2d")!.setTransform(density, 0, 0, density, canvas.width / 2, canvas.width / 2);
      }
      const shown = latest.current;
      if (shown && shown.id === id) for (let i = 0; i < drawn; i++) weave(shown.answers[i], shown.size);
    };
    const watcher = new ResizeObserver(fit);
    watcher.observe(around);
    frame = requestAnimationFrame(tick);
    return () => {
      watcher.disconnect();
      cancelAnimationFrame(frame);
    };
  }, [people]);

  const latestSample = burst?.samples.at(-1);
  const held = latestSample ? latestSample.balances.reduce((sum, balance) => sum + balance, 0) : total;
  const steady = burst?.samples.every(({ balances }) => balances.reduce((sum, balance) => sum + balance, 0) === total) ?? true;

  return (
    <div ref={box} className="relative mx-auto aspect-square w-full max-w-[min(46rem,calc(100dvh-13rem))] max-lg:max-w-[40rem] sideways:max-w-[calc(100dvh-4rem)]">
      <canvas ref={woven} aria-hidden className="absolute inset-0 size-full" />
      <canvas ref={live} aria-hidden className="absolute inset-0 size-full" />
      <div className="absolute inset-0 grid place-items-center">
        <div className="text-center">
          <p className="text-vault-muted text-sm big-text:text-[4.2vw]">In all twelve wallets</p>
          <p data-testid="total" className={cn("font-display tabular mt-1 text-[1.7rem] leading-none big-text:text-[9vw] sm:text-[2.5rem] md:text-[3.1rem] sideways:text-[1.7rem]", !steady && "text-destructive")}>
            {usd(held)}
          </p>
          <p className="text-vault-muted mt-2 text-sm big-text:mx-auto big-text:max-w-[42vw] big-text:text-[4.2vw] big-text:text-balance">
            {!burst || burst.samples.length === 0 ? "for now" : steady ? `the same in all ${burst.samples.length} looks` : "it moved, and it never should"}
          </p>
        </div>
      </div>
      <ul aria-label="The twelve people and what they hold">
        {names.map((name, i) => {
          const { x, y } = seat(i, people, RADIUS * 100);
          return (
            <li key={name} className="absolute flex -translate-x-1/2 -translate-y-[1.05rem] flex-col items-center sm:-translate-y-6 sideways:-translate-y-[1.05rem]" style={{ left: `${(50 + x).toFixed(2)}%`, top: `${(50 + y).toFixed(2)}%` }}>
              <Coin name={name} className="size-8.5 text-sm shadow-[0_0_0_5px_var(--vault)] sm:size-12 sm:text-lg sideways:size-8.5 sideways:text-sm" />
              <span className="sr-only">{name}</span>
              <span className="tabular mt-1.5 rounded-full bg-(--vault)/85 px-1.5 text-xs leading-4 big-text:hidden">{usd(latestSample?.balances[i] ?? total / people)}</span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
