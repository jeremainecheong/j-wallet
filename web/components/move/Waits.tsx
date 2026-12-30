import type { Payment, Recording } from "@/lib/demo/move";

const W = 1000;
const H = 110;
const STEP = 500;

// Every payment of the run as a dot: when it was made and how long it took. A finger, the mouse or the arrow keys move the film.
export function Waits({ run, all, now, say, onSeek }: { run: Recording; all: Payment[]; now: number; say: string; onSeek: (ms: number) => void }) {
  const longest = Math.max(...all.map(({ asked, told }) => told - asked));
  const top = Math.ceil(longest / 250) * 250;
  const x = (ms: number) => (ms / run.lasts) * W;
  const y = (took: number) => H - 3 - (took / top) * (H - 8);
  const dots = (busy: boolean) =>
    all
      .filter((payment) => payment.busy === busy)
      .map(({ asked, told }) => `M${x(asked).toFixed(1)} ${y(told - asked).toFixed(1)}h0`)
      .join("");

  const pick = (event: React.PointerEvent<HTMLDivElement>) => {
    if (event.type === "pointermove" && event.buttons === 0) return;
    const { left, width } = event.currentTarget.getBoundingClientRect();
    onSeek(Math.max(0, Math.min(1, (event.clientX - left) / width)) * run.lasts);
  };
  const key = (event: React.KeyboardEvent) => {
    const next = { ArrowLeft: now - STEP, ArrowRight: now + STEP, Home: 0, End: run.lasts }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    onSeek(Math.max(0, Math.min(run.lasts, next)));
  };

  return (
    <div>
      <p className="text-vault-muted flex justify-between gap-3 text-sm">
        <span>How long each payment took</span>
        <span className="tabular">up to {(longest / 1000).toFixed(1)} s</span>
      </p>
      <div
        role="slider"
        tabIndex={0}
        aria-label="Move through the run"
        aria-valuemin={0}
        aria-valuemax={Math.round(run.lasts / 1000)}
        aria-valuenow={Math.round(now / 1000)}
        aria-valuetext={say}
        onPointerDown={pick}
        onPointerMove={pick}
        onKeyDown={key}
        className="focus-visible:ring-gold/60 relative mt-2 cursor-ew-resize touch-pan-y rounded-lg outline-none focus-visible:ring-[3px]"
      >
        <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" className="h-28 w-full border-b border-white/15" aria-hidden>
          {run.switches.map(({ closed, for: ms }) => (
            <rect key={closed} x={x(closed) - 1.5} width={x(ms) + 3} height={H} fill="currentColor" fillOpacity="0.22" />
          ))}
          <path d={dots(false)} stroke="currentColor" strokeOpacity="0.35" strokeWidth="4" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
          <path d={dots(true)} stroke="currentColor" strokeOpacity="0.9" strokeWidth="4" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
        </svg>
        <span aria-hidden className="bg-gold pointer-events-none absolute inset-y-0 w-px" style={{ left: `${(now / run.lasts) * 100}%` }} />
      </div>
      <p className="text-vault-muted mt-2 flex flex-wrap gap-x-5 text-xs">
        <span className="before:bg-gold before:mr-1.5 before:inline-block before:size-1.5 before:rounded-full before:align-middle">at the shop that moves</span>
        <span className="before:mr-1.5 before:inline-block before:size-1.5 before:rounded-full before:bg-white/40 before:align-middle">at the shop next door</span>
        <span className="before:mr-1.5 before:inline-block before:h-2.5 before:w-1.5 before:bg-white/25 before:align-middle">door shut</span>
      </p>
    </div>
  );
}
