import { Engraving } from "@/components/brand/Engraving";
import { expiry, type SavedCard } from "@/graphql/cards";
import { cn } from "@/lib/utils";
import { brandName } from "./CardBrand";

const METAL: Record<string, string> = {
  visa: "from-neutral-700 via-neutral-900 to-neutral-950 text-white",
  mastercard: "from-neutral-100 via-neutral-300 to-neutral-400 text-neutral-900",
  amex: "from-neutral-400 via-neutral-500 to-neutral-700 text-white",
};

// The default card sits at the front, against the front.
const inPocketOrder = (cards: SavedCard[]) => [...cards].sort((a, b) => Number(a.isDefault) - Number(b.isDefault));

// A saved card as an object: metal, engraving and its number. The name and last four run along the top edge, the part
// that shows when the card is in the pocket.
export function PayCard({ card, className }: { card: SavedCard; className?: string }) {
  return (
    <span
      className={cn(
        "relative isolate block aspect-[1.586] w-full overflow-hidden rounded-[1.1rem] bg-gradient-to-br p-4 text-left shadow-[0_-6px_18px_-8px_oklch(0_0_0/0.45)] ring-1 ring-white/20 ring-inset",
        METAL[card.brand] ?? "from-white via-neutral-100 to-neutral-300 text-neutral-900",
        className,
      )}
    >
      <Engraving seed={card.id} className="-z-10 opacity-25" />
      <span className="flex items-baseline justify-between gap-3">
        <span className="truncate font-semibold tracking-tight">{brandName(card.brand)}</span>
        <span className="tabular shrink-0 text-sm">•••• {card.last4}</span>
      </span>
      <span aria-hidden className="absolute bottom-[34%] left-4 h-7 w-9 rounded-md bg-gradient-to-br from-white/80 to-white/35 ring-1 ring-black/20" />
      <span className="absolute inset-x-4 bottom-4 flex items-end justify-between text-xs">
        <span className="opacity-80">Expires {expiry(card)}</span>
        {card.isDefault && <span className="rounded-full bg-current/15 px-2 py-0.5 font-medium">Pays first</span>}
      </span>
    </span>
  );
}

// The front of the pocket: one plain shape whose top edge is the logo's single curve.
export function PocketFront({ className, children }: { className?: string; children?: React.ReactNode }) {
  return (
    <span className={cn("pocket-front absolute inset-x-0 bottom-0 z-20 block text-left text-white", className)}>
      <span aria-hidden className="pocket-face absolute inset-0 rounded-b-[2rem]" />
      <svg aria-hidden viewBox="0 0 100 100" preserveAspectRatio="none" fill="none" className="absolute inset-x-0 top-0 h-(--sag) w-full overflow-visible">
        <path d="M0 0C18 62 39 100 61 100C76 100 88 87 100 62" stroke="white" strokeOpacity="0.28" vectorEffect="non-scaling-stroke" />
      </svg>
      {children && <span className="absolute inset-x-0 bottom-0 flex items-center gap-3 px-6 pb-5">{children}</span>}
    </span>
  );
}

// Cards view: tap a card to pull it out, tap another to swap.
export function PocketStack({
  cards,
  selected,
  onSelect,
  children,
}: {
  cards: SavedCard[];
  selected: string;
  onSelect: (id: string) => void;
  children: React.ReactNode;
}) {
  const order = inPocketOrder(cards);
  const inside = order.filter((card) => card.id !== selected);
  return (
    <div className="[container-type:inline-size]">
      <div
        className="relative [--ch:calc((100cqw-2.5rem)/1.586)] [--flap:6.25rem] [--lift:calc(var(--ch)*0.94)] [--peek:3.1rem]"
        style={{ height: `calc(var(--lift) + var(--peek) * ${order.length - 1} + var(--flap))` }}
      >
        <div
          role="radiogroup"
          aria-label="Your saved cards"
          data-testid="saved-cards"
          className="absolute inset-0 [clip-path:inset(-2rem_0_0_0_round_0_0_2rem_2rem)]"
        >
          {order.map((card, i) => {
            const out = card.id === selected;
            return (
              <button
                key={card.id}
                type="button"
                role="radio"
                aria-checked={out}
                aria-label={`${brandName(card.brand)} ending ${card.last4}`}
                tabIndex={out ? 0 : -1}
                onClick={() => onSelect(card.id)}
                onKeyDown={(event) => {
                  const step = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[event.key];
                  if (!step) return;
                  event.preventDefault();
                  const next = (i + step + order.length) % order.length;
                  onSelect(order[next].id);
                  (event.currentTarget.parentElement?.children[next] as HTMLElement | undefined)?.focus();
                }}
                className="ease-out-expo focus-visible:ring-ring absolute inset-x-5 top-0 rounded-[1.1rem] outline-none transition-transform duration-700 focus-visible:ring-[3px] motion-reduce:transition-none"
                style={{ transform: out ? "none" : `translateY(calc(var(--lift) + var(--peek) * ${inside.indexOf(card)}))` }}
              >
                <PayCard card={card} />
              </button>
            );
          })}
        </div>
        <PocketFront className="h-(--flap)">{children}</PocketFront>
      </div>
    </div>
  );
}
