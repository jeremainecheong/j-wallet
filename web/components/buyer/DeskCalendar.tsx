"use client";

import { useState } from "react";
import { LogoSymbol } from "@/components/shell/Logo";
import { calm } from "@/lib/motion/calm";
import { cn } from "@/lib/utils";

export type Leaf = { id: string; day: string; what: string; amount: string };

// The days something leaves, as the calendar on a desk. Pressing tears off the leaf on top; after the last comes the first again.
export function DeskCalendar({ leaves, className }: { leaves: Leaf[]; className?: string }) {
  const [at, setAt] = useState(0);
  const [torn, setTorn] = useState<{ leaf: Leaf; key: number } | null>(null);
  const leaf = leaves[at % leaves.length];
  if (!leaf) return null;
  const { month, weekday, day } = words(leaf.day);
  const more = leaves.length > 1;
  const Block = more ? "button" : "div";
  return (
    <Block
      {...(more && {
        type: "button" as const,
        // In the order it is printed, so somebody who speaks to their computer can say what they see.
        "aria-label": `${month}, ${weekday} ${day}: ${leaf.what}, ${leaf.amount}. See the next day`,
        onClick: () => {
          if (!calm()) setTorn({ leaf, key: at });
          setAt(at + 1);
        },
      })}
      className={cn("desk-calendar focus-visible:ring-ring/50 relative block w-60 rounded-[1.1rem] text-left text-[#161a17] outline-none focus-visible:ring-[3px]", more && "pressable cursor-pointer", className)}
    >
      <span aria-hidden className="absolute inset-x-1.5 top-6 -bottom-3 rounded-b-[1rem] bg-[#dfe3da] shadow-[0_22px_26px_-16px_#161a1759]" />
      <span aria-hidden className="absolute inset-x-1 top-6 -bottom-1.5 rounded-b-[1rem] bg-[#eceee7]" />
      <span className="relative flex h-13 items-center justify-between rounded-t-[1.1rem] bg-[#455d49] px-5 text-white">
        <LogoSymbol className="size-5" />
        <span aria-hidden className="flex gap-2">
          <span className="size-2.5 rounded-full bg-[#26352a]" />
          <span className="size-2.5 rounded-full bg-[#26352a]" />
        </span>
      </span>
      <Face leaf={leaf} />
      {torn && <Face key={torn.key} leaf={torn.leaf} className="leaf-torn absolute inset-x-0 top-13 bottom-0" onAnimationEnd={() => setTorn(null)} hidden />}
    </Block>
  );
}

const Face = ({ leaf, hidden, className, onAnimationEnd }: { leaf: Leaf; hidden?: boolean; className?: string; onAnimationEnd?: () => void }) => {
  const { month, day, weekday } = words(leaf.day);
  return (
    <span aria-hidden={hidden} onAnimationEnd={onAnimationEnd} className={cn("leaf relative flex flex-col rounded-b-[1.1rem] bg-[#fdfdfb] px-5 pt-4 pb-4.5 shadow-[inset_0_0_0_1px_#161a1712]", className)}>
      <span className="flex justify-between text-[1.05rem] font-semibold">
        <span>{month}</span> <span className="text-[#59605a]">{weekday}</span>
      </span>{" "}
      <span className="mt-4 text-center font-figure text-[7rem] leading-[0.86]">{day}</span>{" "}
      <span className="mt-5 flex justify-between gap-3 border-t border-dashed border-[#161a1733] pt-3 text-sm">
        <span className="min-w-0 truncate">{leaf.what}</span> <span className="tabular shrink-0 font-semibold">{leaf.amount}</span>
      </span>
    </span>
  );
};

function words(iso: string) {
  const [year, month, day] = iso.split("-").map(Number);
  const date = new Date(year, month - 1, day);
  const say = (options: Intl.DateTimeFormatOptions) => date.toLocaleDateString("en-US", options);
  return { day, month: say({ month: "long" }), weekday: say({ weekday: "long" }) };
}
