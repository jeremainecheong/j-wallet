import { Award } from "@/components/icons";
import { ShopMark } from "@/components/brand/ShopMark";
import { cn } from "@/lib/utils";

// A punch card, each visit leaves the shop's own mark, and the last place is the free one.
// next marks the place the purchase in front of the buyer would fill.
export function StampCard({
  name,
  every,
  stamps,
  next = false,
  full = false,
  size = "small",
  className,
}: {
  name: string | null;
  every: number;
  stamps: number;
  next?: boolean;
  // The reward is waiting to be used.
  full?: boolean;
  size?: "small" | "large";
  className?: string;
}) {
  const paid = every - 1;
  const box = size === "large" ? "size-14 text-2xl" : "size-9";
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
            <ShopMark name={name} className={size === "large" ? box : "size-9 text-base"} />
          </span>
        ) : (
          <span
            key={i}
            className={cn(
              "grid place-items-center rounded-[28%] border-[1.5px] border-dashed border-current/35 font-medium tabular-nums",
              box,
              size === "small" ? "text-xs" : "text-base",
              next && i === have && "border-solid border-current ring-4 ring-current/15",
              i === paid && (full ? "border-solid border-current bg-current" : "border-solid border-current/60"),
            )}
          >
            {i === paid ? <Award className={cn("size-5", full && "text-(--ground,var(--primary-foreground))")} aria-hidden /> : <span className="opacity-60">{i + 1}</span>}
          </span>
        ),
      )}
    </div>
  );
}
