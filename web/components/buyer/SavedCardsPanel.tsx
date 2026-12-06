"use client";

// The buyer's saved cards, next to the wallet balance: add one, choose the
// default that checkout offers first, remove one.
import { Loader2, MoreHorizontal, Plus } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Skeleton } from "@/components/ui/skeleton";
import {
  REMOVE_CARD_MUTATION,
  SAVE_CARD_MUTATION,
  SAVED_CARDS_QUERY,
  SET_DEFAULT_CARD_MUTATION,
  expiry,
  type CardRefVariables,
  type RemoveCardData,
  type SaveCardData,
  type SaveCardVariables,
  type SavedCard,
  type SavedCardsData,
  type SetDefaultCardData,
} from "@/graphql/cards";
import { graphql } from "@/lib/graphql";
import { CardBrand, brandName } from "./CardBrand";
import { CardEntry, type CardEntryHandle } from "./CardEntry";

export function SavedCardsPanel({ hasAccount }: { hasAccount: boolean }) {
  const [cards, setCards] = useState<SavedCard[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [pending, setPending] = useState<string | null>(null);

  useEffect(() => {
    if (!hasAccount) return;
    const controller = new AbortController();
    graphql<SavedCardsData>(SAVED_CARDS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setCards(viewer?.paymentMethods ?? []))
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, [hasAccount]);

  const change = useCallback(async (card: SavedCard, action: "default" | "remove") => {
    setPending(card.id);
    try {
      const variables = { input: { id: card.id } };
      const result =
        action === "default"
          ? (await graphql<SetDefaultCardData, CardRefVariables>(SET_DEFAULT_CARD_MUTATION, variables)).setDefaultPaymentMethod
          : (await graphql<RemoveCardData, CardRefVariables>(REMOVE_CARD_MUTATION, variables)).removePaymentMethod;
      setCards(result.paymentMethods);
      const [error] = result.errors;
      if (error) toast.error(error.message);
      else if (action === "remove") toast.success(`Removed ${brandName(card.brand)} ending ${card.last4}`);
      else toast.success(`${brandName(card.brand)} ending ${card.last4} is now your default`);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Could not change the card.");
    } finally {
      setPending(null);
    }
  }, []);

  if (!hasAccount) {
    return <p className="text-muted-foreground text-sm">Sign in with your email to save cards for one-tap checkout.</p>;
  }
  if (failed) return <p className="text-muted-foreground text-sm">Could not load your cards. Refresh to try again.</p>;
  if (cards === null) return <Skeleton className="h-28 rounded-xl" />;

  return (
    <div className="space-y-3">
      {cards.length === 0 ? (
        <p className="text-muted-foreground text-sm">No saved cards yet. Save one to pay in one tap at checkout.</p>
      ) : (
        <ul className="divide-y rounded-xl border" data-testid="saved-cards">
          {cards.map((card) => (
            <li key={card.id} className="flex items-center gap-3 px-3 py-2.5">
              <CardBrand brand={card.brand} />
              <span className="flex min-w-0 flex-1 flex-col">
                <span className="text-sm font-medium">
                  {brandName(card.brand)} •••• {card.last4}
                </span>
                <span className="text-muted-foreground text-xs">
                  {card.isDefault ? "Default · " : ""}Expires {expiry(card)}
                </span>
              </span>
              <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <Button
                    variant="ghost"
                    size="icon"
                    className="size-8"
                    aria-label={`Options for ${brandName(card.brand)} ending ${card.last4}`}
                    disabled={pending !== null}
                  >
                    {pending === card.id ? <Loader2 className="animate-spin" /> : <MoreHorizontal />}
                  </Button>
                </DropdownMenuTrigger>
                <DropdownMenuContent align="end">
                  <DropdownMenuItem disabled={card.isDefault} onSelect={() => void change(card, "default")}>
                    Make default
                  </DropdownMenuItem>
                  <DropdownMenuSeparator />
                  <DropdownMenuItem variant="destructive" onSelect={() => void change(card, "remove")}>
                    Remove card
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            </li>
          ))}
        </ul>
      )}
      <AddCardDialog onSaved={(card) => setCards((list) => [...(list ?? []).filter((c) => c.id !== card.id), card])}>
        <Button variant="outline" className="w-full">
          <Plus /> Add a card
        </Button>
      </AddCardDialog>
    </div>
  );
}

function AddCardDialog({ onSaved, children }: { onSaved: (card: SavedCard) => void; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const entry = useRef<CardEntryHandle>(null);
  const key = useRef<{ pm: string; key: string } | null>(null);

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const method = await entry.current?.paymentMethod();
      if (!method || "error" in method) return setError(method?.error ?? "Card entry is not ready.");
      if (key.current?.pm !== method.id) key.current = { pm: method.id, key: crypto.randomUUID() };
      const { savePaymentMethod } = await graphql<SaveCardData, SaveCardVariables>(SAVE_CARD_MUTATION, {
        input: {
          stripePaymentMethodId: method.id,
          idempotencyKey: key.current.key,
        },
      });
      const [refusal] = savePaymentMethod.errors;
      if (refusal?.code !== "RETRY") key.current = null;
      if (refusal || !savePaymentMethod.paymentMethod) return setError(refusal?.message ?? "Could not save the card.");
      const card = savePaymentMethod.paymentMethod;
      onSaved(card);
      toast.success(`Saved ${brandName(card.brand)} ending ${card.last4}`);
      setOpen(false);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
    }
  }

  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        if (busy) return;
        setOpen(next);
        if (!next) setError(null);
      }}
    >
      <DialogTrigger asChild>{children}</DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <form onSubmit={save} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle>Add a card</DialogTitle>
            <DialogDescription>
              Stripe keeps the card number. J-Wallet stores only the brand, last four digits and expiry.
            </DialogDescription>
          </DialogHeader>
          <CardEntry ref={entry} disabled={busy} />
          {error && (
            <Alert variant="destructive">
              <AlertDescription>{error}</AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            <Button type="submit" disabled={busy} className="w-full sm:w-auto">
              {busy && <Loader2 className="animate-spin" />}
              Save card
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
