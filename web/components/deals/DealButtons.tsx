"use client";

import { useRouter } from "next/navigation";
import { startTransition, useState } from "react";
import { ChevronRight, Loader2, Plus } from "@/components/icons";
import type { Deal } from "@/graphql/deals";
import { GraphQLRequestError } from "@/lib/graphql";
import { buyDeal, comingBack, dealText, itemText, plainMoney } from "@/lib/deals";

// One row for each deal a shop sells. A tap makes the order and goes to its checkout. comeBack returns here once it is
// paid, and note says what a deal does for the buyer now.
export function DealButtons({ name, deals, comeBack, note = usualNote }: { name: string; deals: Deal[]; comeBack?: boolean; note?: (deal: Deal) => string }) {
  const router = useRouter();
  const [buying, setBuying] = useState<string | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const buy = async (deal: Deal) => {
    if (buying) return;
    setBuying(deal.id);
    setProblem(null);
    try {
      const made = await buyDeal(deal);
      if ("order" in made)
        // Together with the page turn, so the row is ready again for whoever comes back to it.
        return startTransition(() => {
          router.push(`/checkout/${made.order.id}${comeBack ? comingBack() : ""}`);
          setBuying(null);
        });
      setProblem(made.error.message);
    } catch (error) {
      setProblem(error instanceof GraphQLRequestError ? error.message : "That did not go through. Check your connection and try again.");
    }
    setBuying(null);
  };
  return (
    <div className="space-y-2">
      {deals.map((deal) => (
        <button
          key={deal.id}
          type="button"
          disabled={buying !== null}
          aria-busy={buying === deal.id}
          onClick={() => void buy(deal)}
          className="bg-muted/60 hover:bg-muted pressable focus-visible:ring-ring/50 flex min-h-14 w-full items-center gap-3 rounded-2xl px-4 py-2.5 text-left outline-none focus-visible:ring-[3px]"
        >
          <Plus className="size-5 shrink-0" aria-hidden />
          <span className="min-w-0 flex-1 text-sm">
            <span className="block font-medium">
              {deal.item ? itemText(deal.item) : dealText(deal)}
              <span className="sr-only"> at {name}. </span>
            </span>
            <span className="text-muted-foreground block">{note(deal)}</span>
          </span>
          {buying === deal.id ? <Loader2 className="size-5 shrink-0 animate-spin" aria-hidden /> : <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />}
        </button>
      ))}
      {problem && (
        <p role="alert" className="text-destructive text-sm">
          {problem}
        </p>
      )}
    </div>
  );
}

const usualNote = (deal: Deal) => (deal.item ? `${dealText(deal)} to spend. It never runs out` : `${plainMoney(bonus(deal))} extra, and it never runs out`);
const bonus = ({ price, value }: Deal) => ({ ...value, amountMinor: String(BigInt(value.amountMinor) - BigInt(price.amountMinor)) });
