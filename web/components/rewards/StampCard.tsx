import { Award } from "@/components/icons";
import { Coin } from "@/components/brand/Coin";
import { cn } from "@/lib/utils";

// A punch card, struck instead of punched: each visit leaves the shop's own coin, and the last place is the free one.
// next marks the place the purchase in front of the buyer would fill.
export function StampCard({
  name,
  every,
  stamps,
  next = false,
  full = false,
  className,
}: {
  name: string | null;
  every: number;
  stamps: number;
  next?: boolean;
  // The reward is waiting to be used.
  full?: boolean;
  className?: string;
}) {
  const paid = every - 1;
  const have = full ? paid : Math.min(stamps, paid);
  return (
    <div
      role="img"
      aria-label={full ? "Card full: your reward is ready" : `${have} of ${paid} stamps`}
      className={cn("grid justify-items-center gap-2", className)}
      style={{ gridTemplateColumns: `repeat(${every <= 5 ? every : every <= 14 ? Math.ceil(every / 2) : 7}, minmax(0, 1fr))` }}
    >
      {Array.from({ length: every }, (_, i) =>
        i < have ? (
          <span key={i} className="stagger-in" style={{ "--i": i } as React.CSSProperties}>
            <Coin name={name} className="size-9 text-base" />
          </span>
        ) : (
          <span
            key={i}
            className={cn(
              "grid size-9 place-items-center rounded-full border-[1.5px] border-dashed border-current/35 text-xs font-medium tabular-nums",
              next && i === have && "border-solid border-current ring-4 ring-current/15",
              i === paid && (full ? "border-solid border-current bg-current" : "border-solid border-current/60"),
            )}
          >
            {i === paid ? <Award className={cn("size-5", full && "text-background")} aria-hidden /> : <span className="opacity-60">{i + 1}</span>}
          </span>
        ),
      )}
    </div>
  );
}
