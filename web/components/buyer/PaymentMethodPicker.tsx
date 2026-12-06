"use client";

// Choose how to pay by card: one of the buyer's saved cards (the default is
// preselected, so a returning buyer pays in one tap) or a new card, which a
// signed-in buyer can save for next time.
import { Plus } from "lucide-react";
import { useEffect, useImperativeHandle, useRef, useState, type Ref } from "react";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import {
  SAVE_CARD_MUTATION,
  SAVED_CARDS_QUERY,
  expiry,
  type SaveCardData,
  type SaveCardVariables,
  type SavedCard,
  type SavedCardsData,
} from "@/graphql/cards";
import { graphql } from "@/lib/graphql";
import { cn } from "@/lib/utils";
import { CardBrand, brandName } from "./CardBrand";
import { CardEntry, type CardEntryHandle } from "./CardEntry";

export type PaymentChoice = { savedPaymentMethodId: string } | { stripePaymentMethodId: string } | { error: string };

export type PaymentMethodPickerHandle = {
  // Resolves the buyer's choice. A new card with "save" ticked is saved first
  // and comes back as a saved card.
  choice(): Promise<PaymentChoice>;
};

const NEW = "new";

export function PaymentMethodPicker({ ref, disabled }: { ref: Ref<PaymentMethodPickerHandle>; disabled: boolean }) {
  const [cards, setCards] = useState<SavedCard[] | null>(null);
  const [hasAccount, setHasAccount] = useState(false);
  const [selected, setSelected] = useState<string>(NEW);
  const [save, setSave] = useState(true);
  const entry = useRef<CardEntryHandle>(null);
  // One key per new card being saved, so a retry joins the same save.
  const saveKey = useRef<{ pm: string; key: string } | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    graphql<SavedCardsData>(SAVED_CARDS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => {
        const list = viewer?.paymentMethods ?? [];
        setCards(list);
        setHasAccount(Boolean(viewer?.email));
        setSelected(list.find((c) => c.isDefault)?.id ?? list[0]?.id ?? NEW);
      })
      .catch(() => {
        if (!controller.signal.aborted) setCards([]);
      });
    return () => controller.abort();
  }, []);

  useImperativeHandle(
    ref,
    () => ({
      async choice() {
        if (selected !== NEW) return { savedPaymentMethodId: selected };
        const method = await entry.current?.paymentMethod();
        if (!method) return { error: "Card entry is not ready." };
        if ("error" in method) return method;
        if (!hasAccount || !save) return { stripePaymentMethodId: method.id };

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
        return { savedPaymentMethodId: saved.id };
      },
    }),
    [selected, hasAccount, save],
  );

  if (cards === null) return <Skeleton className="h-24 rounded-xl" />;

  return (
    <div className="space-y-3" role="radiogroup" aria-label="Card">
      {cards.map((card) => (
        <CardRow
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
            <span className="text-muted-foreground text-xs">Expires {expiry(card)}</span>
          </span>
          {card.isDefault && <span className="text-muted-foreground text-xs">Default</span>}
        </CardRow>
      ))}
      {cards.length > 0 && (
        <CardRow checked={selected === NEW} disabled={disabled} onSelect={() => setSelected(NEW)} label="Use a new card">
          <span className="bg-muted grid h-7 w-11 place-items-center rounded-[5px]">
            <Plus className="size-4" aria-hidden />
          </span>
          <span className="flex-1 text-sm font-medium">Use a new card</span>
        </CardRow>
      )}
      {selected === NEW && (
        <div className={cn("space-y-3", cards.length > 0 && "bg-muted/40 rounded-xl border p-3")}>
          <CardEntry ref={entry} disabled={disabled} />
          {hasAccount && (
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

function CardRow({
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
        "flex w-full items-center gap-3 rounded-xl border p-3 text-left transition-colors outline-none",
        "focus-visible:ring-ring/50 focus-visible:ring-[3px] disabled:cursor-not-allowed disabled:opacity-60",
        checked ? "border-primary bg-primary/5 ring-primary/20 ring-1" : "hover:bg-muted/50",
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
