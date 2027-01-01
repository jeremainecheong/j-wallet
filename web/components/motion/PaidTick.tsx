"use client";

import { useEffect, useRef } from "react";
import { burst } from "@/lib/motion/burst";
import { cn } from "@/lib/utils";

const BITS = ["#455d49", "#1f2e4a", "#f7e8ae", "#c6d8e6", "#8f9d86"];

// It worked: the ring lands, its tick is drawn, and a few paper bits fly. Once, when it appears (styles: app/motion.css).
export function PaidTick({ bits = BITS, className }: { bits?: readonly string[] | null; className?: string }) {
  const tick = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    if (!bits) return;
    const timer = setTimeout(() => burst(tick.current, bits, { pieces: 16 }), 420);
    return () => clearTimeout(timer);
    // Only when it appears.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  return (
    <span ref={tick} aria-hidden className={cn("paid-tick bg-success text-success-foreground relative grid size-16 shrink-0 place-items-center rounded-full", className)}>
      <svg viewBox="0 0 64 64" fill="none" stroke="currentColor" strokeWidth="6" strokeLinecap="round" strokeLinejoin="round" className="size-full">
        <path d="M19.5 33.5l8.8 8.8L45 24.6" pathLength={1} />
      </svg>
    </span>
  );
}
