import { Award } from "@/components/icons";
import { ShopMark } from "@/components/brand/ShopMark";
import { cn } from "@/lib/utils";

// A punch card, each visit leaves the shop's own mark, and the last place is the free one.
// next marks the place the purchase in front of the buyer would fill; fresh lets the last stamp land. A strip is the small
// one beside a sentence.
export function StampCard({
  name,
  every,
  stamps,
  next = false,
  full = false,
  size = "small",
  fresh = false,
  className,
}: {
  name: string | null;
  every: number;
  stamps: number;
  next?: boolean;
  // The reward is waiting to be used.
  full?: boolean;
  size?: "strip" | "small" | "large";
  fresh?: boolean;
  className?: string;
}) {
  const paid = every - 1;
  const strip = size === "strip";
  const box = { strip: "size-7 text-sm", small: "size-9 text-base", large: "size-auto aspect-square w-full max-w-22 text-3xl" }[size];
  const have = full ? paid : Math.min(stamps, paid);
  return (
    <div
      role="img"
      aria-label={full ? "Card full: your reward is ready" : `${have} of ${paid} stamps`}
      className={cn(strip ? "flex flex-wrap gap-1.5" : size === "large" ? "grid gap-2.5" : "grid justify-items-center gap-2", className)}
      style={strip ? undefined : { gridTemplateColumns: `repeat(${every <= 5 ? every : every <= 14 ? Math.ceil(every / 2) : 7}, minmax(0, 1fr))` }}
    >
      {Array.from({ length: every }, (_, i) =>
        i < have ? (
          <span key={i} className={cn("grid", fresh && i === have - 1 ? "stamp-in" : "stagger-in")} style={{ "--i": i } as React.CSSProperties}>
            <ShopMark name={name} className={box} />
          </span>
        ) : (
          <span
            key={i}
            className={cn(
              "grid place-items-center rounded-[28%] border-[1.5px] border-dashed border-current/35 font-medium tabular-nums",
              box,
              size === "large" ? "text-base" : "text-xs",
              next && i === have && "border-solid border-current ring-4 ring-current/15",
              i === paid && (full ? "border-solid border-current bg-current" : "border-solid border-current/60"),
            )}
          >
            {i === paid ? <Award className={cn(strip ? "size-4" : "size-5", full && "text-(--ground,var(--primary-foreground))")} aria-hidden /> : !strip && <span className="opacity-60">{i + 1}</span>}
          </span>
        ),
      )}
    </div>
  );
}
