"use client";

import { ChevronRight, Plus } from "@/components/icons";
import { PotCoin } from "@/components/savings/PotCoin";
import type { Savings } from "@/graphql/savings";
import { formatMoney } from "@/lib/money";
import { Section } from "./parts";

const SHOWN = 4;

// Pots on the home view: what they hold together, one tap from all of them.
export function PotsPreview({ savings: { pots, total }, onAll }: { savings: Savings; onAll: () => void }) {
  return (
    <Section title="Savings">
      <button
        type="button"
        onClick={onAll}
        data-testid="pots-preview"
        className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex min-h-18 w-full items-center gap-3 px-4 py-3.5 text-left text-sm outline-none focus-visible:ring-[3px]"
      >
        {pots.length === 0 ? (
          <span className="border-foreground/30 grid size-10 shrink-0 place-items-center rounded-full border-[1.5px] border-dashed">
            <Plus className="size-5" aria-hidden />
          </span>
        ) : (
          <span className="flex -space-x-3">
            {pots.slice(0, SHOWN).map((pot, i) => (
              <PotCoin key={pot.id} pot={pot} place={i} className="ring-card ring-2" />
            ))}
          </span>
        )}
        <span className="min-w-0 flex-1">
          <span className="block font-medium">{pots.length === 0 ? "Start a pot" : <span className="tabular">{formatMoney(total)} set aside</span>}</span>
          <span className="text-muted-foreground block truncate">
            {pots.length === 0 ? "Put money aside for something" : pots.length === 1 ? pots[0].name : `In ${pots.length} pots`}
          </span>
        </span>
        <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
      </button>
    </Section>
  );
}
