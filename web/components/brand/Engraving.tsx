import { rosetteFor, rosettePath } from "@/lib/engrave";
import { cn } from "@/lib/utils";

// Loose guilloche across a card or a receipt, seeded so each one is its own. Inherits its colour from the text.
export function Engraving({ seed, className }: { seed: string; className?: string }) {
  const a = rosetteFor(seed);
  const b = rosetteFor(`${seed} reverse`);
  return (
    <svg
      viewBox="0 0 320 200"
      preserveAspectRatio="xMidYMid slice"
      className={cn("pointer-events-none absolute inset-0 size-full", className)}
      fill="none"
      stroke="currentColor"
      strokeWidth="0.6"
      aria-hidden
    >
      <path transform="translate(262 62)" d={rosettePath({ ...a, depth: 0.34 }, 132, 14)} />
      <path transform="translate(262 62)" d={rosettePath({ ...b, depth: 0.2 }, 62, 12)} />
      <path transform="translate(24 214)" d={rosettePath({ ...b, depth: 0.3 }, 104, 12)} strokeOpacity="0.6" />
    </svg>
  );
}
