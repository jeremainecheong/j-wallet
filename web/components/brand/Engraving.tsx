import { hash } from "@/lib/engrave";
import { cn } from "@/lib/utils";

// The logo's one curve, large and soft across a card or a receipt, set a little differently for each. Inherits its colour from
// the text.
export function Engraving({ seed, className }: { seed: string; className?: string }) {
  const h = hash(seed);
  const at = 20 + (h % 60);
  const sag = 90 + ((h >>> 6) % 50);
  return (
    <svg viewBox="0 0 320 200" preserveAspectRatio="none" className={cn("pointer-events-none absolute inset-0 size-full", className)} fill="currentColor" aria-hidden>
      <path d={`M0 ${at}C70 ${at + sag} 210 ${at + sag} 320 ${at - 10}V200H0Z`} fillOpacity="0.35" />
      <path d={`M0 ${at + 60}C90 ${at + 60 + sag} 230 ${at + 40 + sag} 320 ${at + 30}V200H0Z`} fillOpacity="0.35" />
    </svg>
  );
}
