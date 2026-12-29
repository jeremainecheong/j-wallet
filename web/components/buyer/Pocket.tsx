import { Engraving } from "@/components/brand/Engraving";
import { Plus } from "@/components/icons";
import { Skeleton } from "@/components/ui/skeleton";
import { expiry, type SavedCard } from "@/graphql/cards";
import { cn } from "@/lib/utils";
import { brandName } from "./CardBrand";

const METAL: Record<string, string> = {
  visa: "from-neutral-700 via-neutral-900 to-black text-white",
  mastercard: "from-neutral-100 via-neutral-300 to-neutral-400 text-neutral-900",
  amex: "from-neutral-400 via-neutral-500 to-neutral-700 text-white",
};

// The default card sits at the front, against the flap.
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

// The front of the pocket, stitched like the one in the logo.
function Flap({ children }: { children: React.ReactNode }) {
  return (
    <span className="pocket-flap absolute inset-x-0 bottom-0 z-20 flex h-(--flap) items-end rounded-t-xl rounded-b-[2rem] p-5 text-left text-white">
      <span aria-hidden className="absolute inset-2.5 rounded-t-md rounded-b-[1.5rem] border-[1.5px] border-dashed border-white/30" />
      <span className="relative flex w-full items-center gap-3 px-1.5">{children}</span>
    </span>
  );
}

// Home: the pocket closed, cards showing at the top. The height never changes, so nothing under it moves on load.
export function PocketPreview({ cards, note, onOpen }: { cards: SavedCard[] | null; note: string; onOpen: () => void }) {
  if (cards === null) return <Skeleton className="h-49 rounded-[2rem]" />;
  const shown = inPocketOrder(cards).slice(-3);
  const front = shown.at(-1);
  return (
    <button
      type="button"
      onClick={onOpen}
      data-testid="default-card"
      className="group focus-visible:ring-ring/50 relative block h-49 w-full rounded-[2rem] outline-none [--flap:6.25rem] focus-visible:ring-[3px]"
    >
      <span className="absolute inset-0 [clip-path:inset(-2rem_0_0_0_round_0_0_2rem_2rem)]">
        {shown.map((card, i) => (
          <span
            key={card.id}
            className="ease-out-expo absolute inset-x-5 transition-transform duration-500 group-hover:-translate-y-2 motion-reduce:transition-none motion-reduce:group-hover:translate-y-0"
            style={{ top: `${(i + 3 - shown.length) * 1.95}rem`, transitionDelay: `${(shown.length - 1 - i) * 40}ms` }}
          >
            <PayCard card={card} className="pt-2" />
          </span>
        ))}
        {!front && (
          <span className="border-foreground/25 text-muted-foreground absolute inset-x-5 top-8 flex h-40 items-start justify-center gap-2 rounded-[1.1rem] border-2 border-dashed pt-4 text-sm font-medium">
            <Plus className="size-5" aria-hidden /> {note}
          </span>
        )}
      </span>
      <Flap>
        <span className="min-w-0 flex-1">
          <span className="block font-medium">{front ? `${brandName(front.brand)} •••• ${front.last4}` : "No cards yet"}</span>
          <span className="block text-sm text-white/65">{front ? "Picked first at checkout" : "Saved cards live in this pocket"}</span>
        </span>
        <span className="shrink-0 rounded-full bg-white/12 px-3 py-1 text-sm">
          {cards.length === 1 ? "1 card" : `${cards.length} cards`}
        </span>
      </Flap>
    </button>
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
        className="relative [--ch:calc((100cqw-2.5rem)/1.586)] [--flap:5.5rem] [--lift:calc(var(--ch)*0.94)] [--peek:3.1rem]"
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
        <Flap>{children}</Flap>
      </div>
    </div>
  );
}
