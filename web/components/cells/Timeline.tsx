import { breaks, needs, visits, type Run } from "@/lib/demo/cells";

const W = 1000;
const H = 110;
const STEP = 1000;

// The whole run at a glance, and the handle to move through it with a finger, the mouse or the arrow keys. For a broken cell it shows how
// long everybody waited, for a busy one how hard each database worked.
export function Timeline({ run, from, now, say, onSeek }: { run: Run; from: number; now: number; say: string; onSeek: (ms: number) => void }) {
  const to = run.phases.at(-1)!.to;
  const x = (ms: number) => ((ms - from) / (to - from)) * W;
  const busy = run.mode === "busy";
  const all = visits(run).filter(({ asked }) => asked >= from);
  const longest = Math.max(...all.map(({ asked, told }) => told - asked));
  // A root, or everybody who was served at once would be on the bottom line.
  const y = (took: number) => H - 4 - Math.sqrt(took / longest) * (H - 10);
  const dots = (others: boolean) =>
    all
      .filter((visit) => (needs(run, visit) === "nothing") === others)
      .map(({ asked, told }) => `M${x(asked).toFixed(1)} ${y(told - asked).toFixed(1)}h0`)
      .join("");
  const load = (cell: string) => (run.load ?? []).filter(({ at }) => at * 1000 >= from).map((row, i) => `${i ? "L" : "M"}${x(row.at * 1000).toFixed(1)} ${(H - (row[cell] ?? 0) * H).toFixed(1)}`).join("");

  const pick = (event: React.PointerEvent<HTMLDivElement>) => {
    if (event.type === "pointermove" && event.buttons === 0) return;
    const { left, width } = event.currentTarget.getBoundingClientRect();
    onSeek(from + Math.max(0, Math.min(1, (event.clientX - left) / width)) * (to - from));
  };
  const key = (event: React.KeyboardEvent) => {
    const next = { ArrowLeft: now - STEP, ArrowRight: now + STEP, Home: from, End: to }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    onSeek(Math.max(from, Math.min(to, next)));
  };

  return (
    <div>
      <p className="text-vault-muted flex justify-between gap-3 text-sm">
        <span>{busy ? "How busy each cell’s database is" : "How long each payment took"}</span>
        <span className="tabular">{busy ? "up to 100%" : `up to ${(longest / 1000).toFixed(0)} s`}</span>
      </p>
      <div
        role="slider"
        tabIndex={0}
        aria-label="Move through the run"
        aria-valuemin={0}
        aria-valuemax={Math.round((to - from) / 1000)}
        aria-valuenow={Math.round((now - from) / 1000)}
        aria-valuetext={say}
        onPointerDown={pick}
        onPointerMove={pick}
        onKeyDown={key}
        className="focus-visible:ring-gold/60 relative mt-2 cursor-ew-resize touch-pan-y rounded-lg outline-none focus-visible:ring-[3px]"
      >
        <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" className="h-28 w-full border-b border-white/15" aria-hidden>
          {busy ? (
            <>
              {run.moves!.map(({ at }) => (
                <path key={at} d={`M${x(at)} 0V${H}`} stroke="currentColor" strokeOpacity="0.5" strokeDasharray="3 4" vectorEffect="non-scaling-stroke" />
              ))}
              {run.cells.map((cell, i) => (
                <path key={cell} d={load(cell)} fill="none" stroke="currentColor" strokeOpacity={i ? 0.4 : 1} strokeWidth={i ? 1.5 : 2.5} strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
              ))}
            </>
          ) : (
            <>
              {breaks(run).map((phase) => (
                <rect key={phase.from} x={x(phase.from)} width={x(phase.to) - x(phase.from)} height={H} fill="currentColor" fillOpacity="0.12" />
              ))}
              <path d={dots(false)} stroke="currentColor" strokeOpacity="0.95" strokeWidth="4" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
              <path d={dots(true)} stroke="currentColor" strokeOpacity="0.4" strokeWidth="4" strokeLinecap="round" vectorEffect="non-scaling-stroke" />
            </>
          )}
        </svg>
        <span aria-hidden className="bg-gold pointer-events-none absolute inset-y-0 w-px" style={{ left: `${((now - from) / (to - from)) * 100}%` }} />
      </div>
      <p className="text-vault-muted mt-2 flex flex-wrap gap-x-5 text-xs">
        <span className="before:bg-gold before:mr-1.5 before:inline-block before:size-1.5 before:rounded-full before:align-middle">{busy ? "Cell A" : "needs something from cell A"}</span>
        <span className="before:mr-1.5 before:inline-block before:size-1.5 before:rounded-full before:bg-white/40 before:align-middle">{busy ? "Cells B and C" : "everybody else"}</span>
        <span className="before:mr-1.5 before:inline-block before:h-2.5 before:w-1.5 before:bg-white/25 before:align-middle">{busy ? "a shop leaves" : "cell A is broken"}</span>
      </p>
    </div>
  );
}
