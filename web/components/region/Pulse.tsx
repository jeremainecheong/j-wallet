import { BEFORE, gap, type Answer } from "@/lib/demo/region";

/** One line for everybody who was told yes, at the moment they were. The hole in it is what a customer would have noticed. */
export function Pulse({ answers, ms, until, still }: { answers: Answer[]; ms: number; until: number; /** Nobody was told yes for so many seconds, if anybody would notice. */ still: string | null }) {
  const x = (at: number) => ((at + BEFORE) / (until + BEFORE)) * 1000;
  const { from, to } = gap(answers);
  const lines = answers.filter(([, confirmed]) => confirmed <= ms && confirmed > -BEFORE);
  return (
    <div className="relative">
      <svg viewBox="0 0 1000 60" preserveAspectRatio="none" aria-hidden className="h-10 w-full lg:h-14">
        <path d="M0 59.5H1000" stroke="white" strokeOpacity="0.2" vectorEffect="non-scaling-stroke" />
        <path d={lines.map(([, confirmed]) => `M${x(confirmed).toFixed(1)} 6V60`).join("")} stroke="var(--gold)" strokeOpacity="0.85" strokeWidth="1" vectorEffect="non-scaling-stroke" fill="none" />
      </svg>
      <div className="text-vault-muted relative mt-1.5 h-5 text-xs lg:text-sm">
        {ms >= 0 && (
          <span className="absolute whitespace-nowrap" style={{ left: `${x(0) / 10}%` }}>
            Region lost
          </span>
        )}
      </div>
      {still && ms >= to && (
        <span className="view-in tabular absolute top-0 grid h-10 place-items-center text-sm font-medium lg:h-14 lg:text-base" style={{ left: `${x(from) / 10}%`, width: `${(x(to) - x(from)) / 10}%` }}>
          {still}
        </span>
      )}
    </div>
  );
}
