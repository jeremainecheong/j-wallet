"use client";

import { useState } from "react";
import { smooth } from "@/components/charts/TrendChart";
import { paces, type Burst } from "@/lib/demo/burst";
import { cn } from "@/lib/utils";

const W = 600; // what smooth() draws in
const H = 64;
const WIDTH = 250;

// Three measurements of one burst, one under the other on the same clock: how fast it went, how many payments it
// allowed itself at once, and how long somebody else waited meanwhile. A finger, the mouse or the arrow keys read all three.
export function Tracks({ burst }: { burst: Burst }) {
  const [at, setAt] = useState<number | null>(null);
  const { samples } = burst;
  const elapsed = Math.max(burst.elapsed, 1);
  const speed = paces(burst.answers, burst.elapsed, WIDTH);
  if (speed.length < 2 || samples.length < 2) return <div className="h-[23rem]" />;

  const span = Math.max(elapsed, samples.at(-1)!.at);
  const x = (ms: number) => (ms / span) * W;
  const most = Math.max(...speed, 1);
  const bearable = burst.bearable ?? 0;
  const slowest = Math.max(...samples.map(({ others }) => others));
  const top = Math.max(bearable * 1.35, slowest * 1.1, 1);
  const y = (value: number, max: number) => H - 1 - (value / max) * (H - 6);

  const index = at === null ? null : samples.reduce((best, sample, i) => (Math.abs(sample.at - at) < Math.abs(samples[best].at - at) ? i : best), 0);
  const sample = index === null ? null : samples[index];
  const then = sample ? speed[Math.min(Math.floor(sample.at / WIDTH), speed.length - 1)] : null;
  const steps = samples.map(({ at: ms, limit }, i) => `${i === 0 ? `M0 ${y(limit, burst.most_at_once)}` : `H${x(ms).toFixed(1)}V${y(limit, burst.most_at_once).toFixed(1)}`}`).join("") + `H${W}`;

  const pick = (event: React.PointerEvent<HTMLDivElement>) => {
    const { left, width } = event.currentTarget.getBoundingClientRect();
    setAt(Math.max(0, Math.min(1, (event.clientX - left) / width)) * span);
  };
  const key = (event: React.KeyboardEvent) => {
    const now = index ?? samples.length - 1;
    const next = { ArrowLeft: Math.max(0, now - 1), ArrowRight: Math.min(samples.length - 1, now + 1), Home: 0, End: samples.length - 1 }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    setAt(samples[next].at);
  };
  const reading = sample ?? samples.at(-1)!;

  return (
    <div
      role="slider"
      tabIndex={0}
      aria-label="The burst, moment by moment"
      aria-valuemin={0}
      aria-valuemax={samples.length - 1}
      aria-valuenow={index ?? samples.length - 1}
      aria-valuetext={`${(reading.at / 1000).toFixed(1)} seconds in: ${reading.limit} at once, somebody else waited ${reading.others} milliseconds`}
      onPointerMove={pick}
      onPointerDown={pick}
      onPointerLeave={() => setAt(null)}
      onKeyDown={key}
      onBlur={() => setAt(null)}
      className="focus-visible:ring-ring/60 relative touch-pan-y space-y-6 rounded-lg outline-none focus-visible:ring-[3px] focus-visible:ring-offset-8 focus-visible:ring-offset-[var(--vault)]"
    >
      <Track name="Payments a second" value={then === null ? `${Math.round(most)} at its fastest` : `${Math.round(then)}`}>
        <path d={`${smooth(speed.map((v, i) => [x((i + 0.5) * WIDTH), y(v, most)]))}`} fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" strokeLinecap="round" />
      </Track>
      <Track name="Allowed at once" value={sample ? `${sample.limit}` : `${samples.at(-1)!.limit} of ${burst.most_at_once} at the end`}>
        <path d={`${steps}V${H}H0Z`} fill="currentColor" fillOpacity="0.1" />
        <path d={steps} fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" />
      </Track>
      <Track name="What somebody else’s wallet takes to open" value={sample ? `${sample.others} ms` : `${slowest} ms at its slowest`}>
        <line x1="0" x2={W} y1={y(bearable, top)} y2={y(bearable, top)} stroke="currentColor" strokeOpacity="0.55" strokeWidth="1.5" strokeDasharray="6 4" vectorEffect="non-scaling-stroke" />
        <path d={samples.map((s, i) => `${i === 0 ? "M" : "L"}${x(s.at).toFixed(1)} ${y(s.others, top).toFixed(1)}`).join("")} fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" strokeLinejoin="round" />
      </Track>
      <p className="text-muted-foreground flex justify-between text-xs">
        <span>Above the broken line, {bearable} ms, the burst halves itself</span>
        <span className="tabular shrink-0 pl-3">{sample ? `${(sample.at / 1000).toFixed(1)} s in` : `${(elapsed / 1000).toFixed(1)} s`}</span>
      </p>
      {sample && <span aria-hidden className="pointer-events-none absolute inset-y-0 w-px bg-foreground/40" style={{ left: `${(sample.at / span) * 100}%` }} />}
    </div>
  );
}

function Track({ name, value, className, children }: { name: string; value: string; className?: string; children: React.ReactNode }) {
  return (
    <div className={cn("pointer-events-none", className)}>
      <p className="flex items-baseline justify-between gap-3 text-sm big-text:flex-col big-text:gap-0">
        <span className="text-muted-foreground">{name}</span>
        <span className="tabular shrink-0 font-medium">{value}</span>
      </p>
      <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" className="mt-2 h-16 w-full overflow-visible border-b border-foreground/15" aria-hidden>
        {children}
      </svg>
    </div>
  );
}
