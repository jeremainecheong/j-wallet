import { expiry, type SavedCard } from "@/graphql/cards";
import { brandName, cardStock } from "@/components/buyer/CardBrand";
import { Chip } from "./Chip";

// The default card stands at the front, against the leather.
const inOrder = (cards: SavedCard[]) => [...cards].sort((a, b) => Number(a.isDefault) - Number(b.isDefault));

// A saved card as the thing itself. Its name and last four run along the top edge, the part that shows while it stands in
// the wallet.
function PayCard({ card }: { card: SavedCard }) {
  return (
    <span className="relative block size-full text-left" style={cardStock(card.brand)}>
      <span className="flex h-(--strip) items-center justify-between gap-3 px-4">
        <span className="truncate text-[1.05rem] font-semibold tracking-tight">{brandName(card.brand)}</span>
        <span className="tabular shrink-0">•••• {card.last4}</span>
      </span>
      <Chip className="absolute top-[38%] left-4 w-[11cqw]" />
      <span className="absolute inset-x-4 bottom-[3.4cqw] flex items-end justify-between text-sm">
        <span>Expires {expiry(card)}</span>
        {card.isDefault && <span className="font-semibold">Pays first</span>}
      </span>
    </span>
  );
}

// Cards view: tap a card to pull it out, tap another to swap. What can be done with it sits on the leather (children).
export function SavedCards({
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
  const order = inOrder(cards);
  const inside = order.filter((card) => card.id !== selected);
  return (
    <div className="leather leather-low leather-saved mx-auto" style={{ "--rows": inside.length } as React.CSSProperties}>
      <div className="relative">
        <span aria-hidden className="leather-back" />
        <div role="radiogroup" aria-label="Your saved cards" data-testid="saved-cards" className="leather-cards">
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
                className="leather-card outline-none focus-visible:ring-[3px] focus-visible:ring-[#f59db4]"
                data-out={out || undefined}
                style={{ "--i": out ? 0 : inside.indexOf(card) } as React.CSSProperties}
              >
                <PayCard card={card} />
              </button>
            );
          })}
        </div>
        <div className="leather-front">
          <div className="flex flex-wrap items-center gap-3">{children}</div>
        </div>
      </div>
    </div>
  );
}
