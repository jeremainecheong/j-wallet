"use client";

// Choose how to pay by card: one of the buyer's saved cards (the default is
// preselected, so a returning buyer pays in one tap) or a new card, which a
// signed-in buyer can save for next time.
import { Plus } from "@/components/icons";
import { useEffect, useImperativeHandle, useRef, useState, type Ref } from "react";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import {
  REMOVE_CARD_MUTATION,
  SAVE_CARD_MUTATION,
  SAVED_CARDS_QUERY,
  expiry,
  type CardRefVariables,
  type RemoveCardData,
  type SaveCardData,
  type SaveCardVariables,
  type SavedCard,
  type SavedCardsData,
} from "@/graphql/cards";
import { graphql } from "@/lib/graphql";
import { cn } from "@/lib/utils";
import { CardBrand, brandName } from "./CardBrand";
import { CardEntry, type CardEntryHandle } from "./CardEntry";
import { useReady } from "./useReady";

// fresh marks a card saved by this very choice: if the payment then fails,
// the caller drops it again with discardCard, so a declined card is never kept.
export type PaymentChoice =
  | { savedPaymentMethodId: string; fresh?: true }
  | { stripePaymentMethodId: string }
  | { error: string };

export async function discardCard(id: string): Promise<void> {
  try {
    await graphql<RemoveCardData, CardRefVariables>(REMOVE_CARD_MUTATION, { input: { id } });
  } catch {
    // Best effort: the buyer can still remove it from the Cards tab.
  }
}

export type PaymentMethodPickerHandle = {
  // Resolves the buyer's choice. A new card with "save" ticked is saved first
  // and comes back as a saved card.
  choice(): Promise<PaymentChoice>;
  // False while the saved cards or the card fields are on their way.
  ready(): boolean;
};

const CARD_WAIT_MS = 8_000;

// Someone may press Pay before the cards are there: wait for them instead of refusing.
export async function whenReady(card: { current: PaymentMethodPickerHandle | null }): Promise<void> {
  for (const until = Date.now() + CARD_WAIT_MS; !card.current?.ready() && Date.now() < until; ) await new Promise((done) => setTimeout(done, 50));
}

const NEW = "new";

// prefer reselects what the buyer picked before a failed attempt ("new" or a
// card id); hide leaves out cards that were just discarded.
export function PaymentMethodPicker({
  ref,
  disabled,
  prefer,
  hide = [],
  guest = false,
  keep = false,
  current,
  onReady,
}: {
  ref: Ref<PaymentMethodPickerHandle>;
  disabled: boolean;
  prefer?: string;
  hide?: string[];
  // Not signed in, so there are no saved cards to ask for.
  guest?: boolean;
  // Always saves a new card, because it is charged again later.
  keep?: boolean;
  // Starts on this card instead of the default one.
  current?: string | null;
  // Whether choice() has something to give.
  onReady?: (ready: boolean) => void;
}) {
  const [cards, setCards] = useState<SavedCard[] | null>(guest ? [] : null);
  const [hasAccount, setHasAccount] = useState(false);
  const [selected, setSelected] = useState<string>(NEW);
  const [save, setSave] = useState(true);
  const entry = useRef<CardEntryHandle>(null);
  const [entryReady, setEntryReady] = useState(false);
  useReady(cards !== null && (selected !== NEW || entryReady), onReady);
  // One key per new card being saved, so a retry joins the same save.
  const saveKey = useRef<{ pm: string; key: string } | null>(null);

  useEffect(() => {
    if (guest) return;
    const controller = new AbortController();
    graphql<SavedCardsData>(SAVED_CARDS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => {
        const list = (viewer?.paymentMethods ?? []).filter((c) => !hide.includes(c.id));
        setCards(list);
        setHasAccount(Boolean(viewer?.email));
        const preferred = prefer === NEW || list.some((c) => c.id === prefer) ? prefer : undefined;
        setSelected(preferred ?? list.find((c) => c.id === current)?.id ?? list.find((c) => c.isDefault)?.id ?? list[0]?.id ?? NEW);
      })
      .catch(() => {
        if (!controller.signal.aborted) setCards([]);
      });
    return () => controller.abort();
    // Read once on mount: a remount after a failed attempt brings new values.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useImperativeHandle(
    ref,
    () => ({
      ready: () => cards !== null && (selected !== NEW || entry.current !== null),
      async choice() {
        if (selected !== NEW) return { savedPaymentMethodId: selected };
        const method = await entry.current?.paymentMethod();
        if (!method) return { error: "Card entry is not ready." };
        if ("error" in method) return method;
        if (!keep && (!hasAccount || !save)) return { stripePaymentMethodId: method.id };

        if (saveKey.current?.pm !== method.id) saveKey.current = { pm: method.id, key: crypto.randomUUID() };
        const { savePaymentMethod } = await graphql<SaveCardData, SaveCardVariables>(SAVE_CARD_MUTATION, {
          input: {
            stripePaymentMethodId: method.id,
            idempotencyKey: saveKey.current.key,
          },
        });
        const [error] = savePaymentMethod.errors;
        if (error || !savePaymentMethod.paymentMethod) return { error: error?.message ?? "Could not save the card." };
        const saved = savePaymentMethod.paymentMethod;
        saveKey.current = null;
        setCards((list) => [...(list ?? []), saved]);
        setSelected(saved.id);
        return { savedPaymentMethodId: saved.id, fresh: true };
      },
    }),
    [cards, selected, hasAccount, save, keep],
  );

  if (cards === null) return <Skeleton className="h-24 rounded-xl" />;

  return (
    <div className="space-y-3" role="radiogroup" aria-label="Card">
      {cards.map((card) => (
        <ChoiceRow
          key={card.id}
          checked={selected === card.id}
          disabled={disabled}
          onSelect={() => setSelected(card.id)}
          label={`${brandName(card.brand)} ending ${card.last4}`}
        >
          <CardBrand brand={card.brand} />
          <span className="flex min-w-0 flex-1 flex-col">
            <span className="text-sm font-medium">
              {brandName(card.brand)} •••• {card.last4}
            </span>
            <span className="text-muted-foreground text-sm">Expires {expiry(card)}</span>
          </span>
          {card.isDefault && <span className="text-muted-foreground text-sm">Default</span>}
        </ChoiceRow>
      ))}
      {cards.length > 0 && (
        <ChoiceRow checked={selected === NEW} disabled={disabled} onSelect={() => setSelected(NEW)} label="Use a new card">
          <span className="bg-muted grid h-7 w-11 place-items-center rounded-[5px]">
            <Plus className="size-4" aria-hidden />
          </span>
          <span className="flex-1 text-sm font-medium">Use a new card</span>
        </ChoiceRow>
      )}
      {selected === NEW && (
        <div className={cn("space-y-3", cards.length > 0 && "bg-muted/50 rounded-xl p-3")}>
          <CardEntry ref={entry} disabled={disabled} onReady={setEntryReady} />
          {keep ? (
            <p className="text-muted-foreground text-sm">It is kept with your cards, and the shop never sees its number.</p>
          ) : hasAccount && (
            <div className="flex items-center gap-2">
              <Checkbox id="save-card" checked={save} onCheckedChange={(v) => setSave(v === true)} disabled={disabled} />
              <Label htmlFor="save-card" className="text-sm font-normal">
                Save this card for faster checkout
              </Label>
            </div>
          )}
        </div>
      )}
    </div>
  );
}

// One option of a list to pay or top up with.
export function ChoiceRow({
  checked,
  disabled,
  onSelect,
  label,
  children,
}: {
  checked: boolean;
  disabled: boolean;
  onSelect: () => void;
  label: string;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      role="radio"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={onSelect}
      className={cn(
        "flex w-full items-center gap-3 rounded-xl border border-transparent p-3 text-left transition-colors outline-none",
        "focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-60",
        checked ? "border-primary bg-primary/5 ring-primary/15 ring-1" : "bg-muted/50 hover:bg-muted",
      )}
    >
      {children}
      <span
        aria-hidden
        className={cn("grid size-4 shrink-0 place-items-center rounded-full border", checked ? "border-primary" : "border-input")}
      >
        {checked && <span className="bg-primary size-2 rounded-full" />}
      </span>
    </button>
  );
}
