import { Coin } from "@/components/brand/Coin";
import type { Pot } from "@/graphql/savings";
import { filled } from "@/lib/savings";
import { cn } from "@/lib/utils";

// A pot is a pale tile that fills with colour from the bottom as money goes in. Without a goal it is either empty or full.
export function PotCoin({ pot, className }: { pot: Pick<Pot, "name" | "balance" | "goal">; className?: string }) {
  const share = filled(pot) ?? (pot.balance.amountMinor === "0" ? 0 : 100);
  // The first cents show, and a pot that is nearly there does not look finished.
  const level = share === 0 || share === 100 ? share : Math.min(94, Math.max(8, share));
  return (
    <span aria-hidden className={cn("relative grid size-10 shrink-0 rounded-[28%]", className)}>
      <Coin name={pot.name} finish="pearl" className="col-start-1 row-start-1 size-full text-[length:inherit]" />
      <Coin
        name={pot.name}
        finish="ink"
        className="ease-out-expo col-start-1 row-start-1 size-full text-[length:inherit] transition-[clip-path] duration-1000 [clip-path:inset(var(--empty)_0_0_0)] motion-reduce:transition-none"
        style={{ "--empty": `${100 - level}%` } as React.CSSProperties}
      />
    </span>
  );
}
