import { Plus } from "@/components/icons";
import type { Pot } from "@/graphql/savings";
import { filled } from "@/lib/savings";
import { cn } from "@/lib/utils";

type Level = Pick<Pot, "balance" | "goal">;

// A pot has a colour of its own, by the order they were made, so two beside each other never look alike: what is in it, and
// the same colour paler for what is not yet.
const COLOURS = [
  { full: "#f7e8ae", pale: "#fdf9e9", line: "#e8d993" },
  { full: "#c6d8e6", pale: "#eff5f9", line: "#b3c8d8" },
  { full: "#b9c8b1", pale: "#eaf0e6", line: "#a6b79d" },
  { full: "#e3e6df", pale: "#ffffff", line: "#d3d8cf" },
  { full: "#ecccc0", pale: "#fbf1ed", line: "#dcb8aa" },
];
export const potColours = (place: number) => COLOURS[Math.max(0, place) % COLOURS.length];

// How much of it is coloured, 0 to 100. Without a goal a pot is either empty or full; the first cents show, and one that is
// nearly there does not look finished.
export function potLevel(pot: Level): number {
  const share = filled(pot) ?? (pot.balance.amountMinor === "0" ? 0 : 100);
  return share === 0 || share === 100 ? share : Math.min(94, Math.max(6, share));
}

// What is in a small pot, as its colour rising from the bottom. A large one has PotLiquid.
function PotFill({ pot, place, className }: { pot: Level; place: number; className?: string }) {
  const { full, pale, line } = potColours(place);
  return (
    <span aria-hidden className={cn("absolute inset-0 overflow-hidden rounded-[inherit]", className)} style={{ background: pale, boxShadow: `inset 0 0 0 1px ${line}` }}>
      <span className="ease-out-expo absolute inset-0 transition-transform duration-1000 motion-reduce:transition-none" style={{ background: full, transform: `translateY(${100 - potLevel(pot)}%)` }} />
    </span>
  );
}

/** A pot, small: its first letter on its own colour, or a plus while it has no name. */
export function PotCoin({ pot, place, className }: { pot: Level & Pick<Pot, "name">; place: number; className?: string }) {
  return (
    <span aria-hidden className={cn("font-display relative grid size-10 shrink-0 place-items-center rounded-[28%] leading-none text-[#161a17]", className)}>
      <PotFill pot={pot} place={place} />
      {pot.name.trim() ? <span className="relative text-[1.05em]">{pot.name.trim().charAt(0).toUpperCase()}</span> : <Plus className="relative size-[0.9em] opacity-60" />}
    </span>
  );
}
