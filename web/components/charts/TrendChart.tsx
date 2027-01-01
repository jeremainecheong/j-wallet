"use client";

import { useId, useState } from "react";
import { cn } from "@/lib/utils";

export type TrendPoint = { label: string; value: number; display: string; note?: string };

const W = 600;
const H = 160;
const TOP = 14;

// A trend you can run a finger along: the figure, its day and a marker follow. Arrow keys do the same.
export function TrendChart({
  points,
  before,
  label,
  className,
  children,
}: {
  points: TrendPoint[];
  // The same stretch of an earlier time, drawn behind as a thin broken line.
  before?: number[];
  // What the line shows, for screen readers.
  label: string;
  className?: string;
  // The headline above the line; gets the point under the pointer, or null at rest.
  children?: (point: TrendPoint | null) => React.ReactNode;
}) {
  const id = useId();
  const [at, setAt] = useState<number | null>(null);
  const active = at === null ? null : (points[Math.min(at, points.length - 1)] ?? null);
  const earlier = before?.slice(0, points.length) ?? [];
  const max = Math.max(1, ...points.map((p) => p.value), ...earlier);
  const x = (i: number) => (points.length < 2 ? W / 2 : (i / (points.length - 1)) * W);
  const y = (value: number) => H - 2 - (value / max) * (H - TOP - 2);
  const line = smooth(points.map((p, i) => [x(i), y(p.value)]));
  const index = active ? Math.min(at!, points.length - 1) : points.length - 1;
  // Nothing came in yet: the line lies at the bottom, and the room above it would only look broken.
  const empty = points.every((p) => p.value === 0) && !earlier.some(Boolean);

  const pick = (event: React.PointerEvent<HTMLDivElement>) => {
    const box = event.currentTarget.getBoundingClientRect();
    const ratio = (event.clientX - box.left) / box.width;
    setAt(Math.max(0, Math.min(points.length - 1, Math.round(ratio * (points.length - 1)))));
  };
  const key = (event: React.KeyboardEvent) => {
    const last = points.length - 1;
    const now = at ?? last;
    const next = { ArrowLeft: Math.max(0, now - 1), ArrowRight: Math.min(last, now + 1), Home: 0, End: last }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    setAt(next);
  };
  if (points.length === 0) return <>{children?.(null)}</>;

  return (
    <>
      {children?.(active)}
      <div
        role="slider"
        tabIndex={0}
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={points.length - 1}
        aria-valuenow={index}
        aria-valuetext={`${points[index].label}: ${points[index].display}`}
        onPointerMove={pick}
        onPointerDown={pick}
        onPointerLeave={() => setAt(null)}
        onPointerCancel={() => setAt(null)}
        onKeyDown={key}
        onBlur={() => setAt(null)}
        className={cn("focus-visible:ring-ring/60 relative touch-pan-y rounded-lg outline-none focus-visible:ring-[3px]", className, empty && "h-10 md:h-10")}
      >
        <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" className="draw-line size-full overflow-visible" aria-hidden>
          <defs>
            <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stopColor="currentColor" stopOpacity="0.26" />
              <stop offset="1" stopColor="currentColor" stopOpacity="0" />
            </linearGradient>
          </defs>
          <path d={`${line}L${W} ${H}L0 ${H}Z`} fill={`url(#${id})`} className="fade-in-late" />
          {earlier.length > 1 && (
            <path d={smooth(earlier.map((value, i) => [x(i), y(value)]))} fill="none" stroke="currentColor" strokeOpacity="0.45" strokeWidth="1.5" strokeDasharray="1 6" vectorEffect="non-scaling-stroke" strokeLinecap="round" className="fade-in-late" />
          )}
          <path d={line} fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" strokeLinecap="round" />
        </svg>
        <span
          aria-hidden
          className={cn("absolute inset-y-0 w-px bg-current transition-opacity duration-150", active ? "opacity-35" : "opacity-0")}
          style={{ left: `${(x(index) / W) * 100}%` }}
        />
        <span
          aria-hidden
          className="absolute size-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-current ring-4 ring-current/20"
          style={{ left: `${(x(index) / W) * 100}%`, top: `${(y(points[index].value) / H) * 100}%` }}
        />
      </div>
    </>
  );
}

// Monotone cubic through the points: smooth, but it never dips below a real value the way a loose spline does.
export function smooth(p: [number, number][]): string {
  if (p.length === 0) return "";
  if (p.length === 1) return `M0 ${p[0][1]}L${W} ${p[0][1]}`;
  const slope = p.slice(1).map(([x, y], i) => (y - p[i][1]) / (x - p[i][0]));
  const tangent = p.map((_, i) => {
    if (i === 0) return slope[0];
    if (i === p.length - 1) return slope[i - 1];
    const [a, b] = [slope[i - 1], slope[i]];
    return a * b <= 0 ? 0 : (2 * a * b) / (a + b);
  });
  let d = `M${p[0][0].toFixed(1)} ${p[0][1].toFixed(1)}`;
  for (let i = 1; i < p.length; i++) {
    const [x0, y0] = p[i - 1];
    const [x1, y1] = p[i];
    const third = (x1 - x0) / 3;
    d += `C${(x0 + third).toFixed(1)} ${(y0 + tangent[i - 1] * third).toFixed(1)} ${(x1 - third).toFixed(1)} ${(y1 - tangent[i] * third).toFixed(1)} ${x1.toFixed(1)} ${y1.toFixed(1)}`;
  }
  return d;
}
