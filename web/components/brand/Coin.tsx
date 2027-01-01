import { finishFor, type Finish } from "@/lib/engrave";
import { cn } from "@/lib/utils";

const FINISH_CLASS: Record<Finish, string> = {
  silver: "coin-silver text-[#2f4235]",
  graphite: "coin-graphite text-[#fff]",
  pearl: "coin-pearl text-[#3a2d0c]",
  ink: "coin-ink text-[#fff]",
};

// A shop's or a person's mark: a rounded tile with their first letter, in one of four paints drawn from the name, so it is the
// same on every screen. (The name of this component is historical; nothing in the app is a coin.) Decoration: it always sits
// next to the name in text.
export function Coin({ name, className, finish, style }: { name: string | null | undefined; className?: string; finish?: Finish; style?: React.CSSProperties }) {
  const label = name?.trim() || "?";
  return (
    <span
      aria-hidden
      className={cn("font-display relative grid size-10 shrink-0 place-items-center rounded-[28%] leading-none [print-color-adjust:exact]", FINISH_CLASS[finish ?? finishFor(label)], className)}
      style={style}
    >
      <span className="text-[1.05em]">{label.charAt(0).toUpperCase()}</span>
    </span>
  );
}

// The same tile, large. Its letter fills it; the parent sets the width.
export function BigCoin({ name, className }: { name: string; className?: string }) {
  const label = name.trim() || "Your shop";
  return (
    <span aria-hidden className={cn("font-display @container grid aspect-square place-items-center rounded-[26%] leading-none", FINISH_CLASS[finishFor(label)], className)}>
      <span className="text-[56cqw]">{label.charAt(0).toUpperCase()}</span>
    </span>
  );
}
