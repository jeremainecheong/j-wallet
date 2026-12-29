import { useId } from "react";
import { finishFor, rosetteFor, rosettePath, type Finish } from "@/lib/engrave";
import { cn } from "@/lib/utils";

const FINISH_CLASS: Record<Finish, string> = {
  silver: "coin-silver text-neutral-900",
  graphite: "coin-graphite text-white",
  pearl: "coin-pearl text-neutral-900",
  ink: "coin-ink text-white",
};

// A struck coin with its own engraving, drawn from the name. Every shop and person gets one, and it is the same coin
// wherever they appear. Decoration: always sits next to the name in text.
export function Coin({ name, className, finish, style }: { name: string | null | undefined; className?: string; finish?: Finish; style?: React.CSSProperties }) {
  const label = name?.trim() || "?";
  return (
    <span
      aria-hidden
      className={cn("relative grid size-10 shrink-0 place-items-center rounded-full", FINISH_CLASS[finish ?? finishFor(label)], className)}
      style={style}
    >
      <svg viewBox="-50 -50 100 100" className="absolute inset-0 size-full" fill="none" stroke="currentColor">
        <circle r="46" strokeWidth="4" strokeOpacity="0.28" strokeDasharray="1.6 2.2" />
        <path d={rosettePath(rosetteFor(label), 41, 8)} strokeWidth="1" strokeOpacity="0.42" />
      </svg>
      <span className="font-display relative text-[1.05em] leading-none">{label.charAt(0).toUpperCase()}</span>
    </span>
  );
}

// The same coin struck large, with the name running round the rim.
export function BigCoin({ name, className }: { name: string; className?: string }) {
  const id = useId();
  const label = name.trim() || "Your shop";
  const rosette = rosetteFor(label);
  const rim = `${label} · `.toUpperCase();
  const lap = 2 * Math.PI * 82;
  // Whole repeats of the name, stretched to close the circle exactly.
  const repeats = Math.max(1, Math.floor(lap / (rim.length * 9.2)));
  return (
    <span aria-hidden className={cn("relative grid aspect-square place-items-center rounded-full", FINISH_CLASS[finishFor(label)], className)}>
      <svg viewBox="-100 -100 200 200" className="absolute inset-0 size-full" fill="none" stroke="currentColor">
        <circle r="96.5" strokeWidth="5" strokeOpacity="0.35" strokeDasharray="1.1 1.5" />
        <circle r="92" strokeWidth="0.6" strokeOpacity="0.5" />
        <circle r="74" strokeWidth="0.6" strokeOpacity="0.5" />
        <path d={rosettePath(rosette, 71, 18)} strokeWidth="0.55" strokeOpacity="0.6" />
        <path d={rosettePath({ ...rosette, turns: rosette.turns + rosette.petals, depth: 0.3 }, 44, 26)} strokeWidth="0.45" strokeOpacity="0.5" />
        <path id={id} d="M0 79.5A79.5 79.5 0 0 1 0 -79.5A79.5 79.5 0 0 1 0 79.5" stroke="none" />
        <text fill="currentColor" stroke="none" fontSize="10.5" fontWeight="600" fillOpacity="0.85">
          <textPath href={`#${id}`} textLength={2 * Math.PI * 79.5 - 1} lengthAdjust="spacing">
            {rim.repeat(repeats)}
          </textPath>
        </text>
      </svg>
      <span className="coin-boss font-display relative grid size-[34%] place-items-center rounded-full text-[length:min(4.4rem,16cqw)] leading-none">
        {label.charAt(0).toUpperCase()}
      </span>
    </span>
  );
}
