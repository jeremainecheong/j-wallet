"use client";

import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { brandName } from "@/components/buyer/CardBrand";
import {
  REMOVE_CARD_MUTATION,
  SAVED_CARDS_QUERY,
  SET_DEFAULT_CARD_MUTATION,
  type CardRefVariables,
  type RemoveCardData,
  type SavedCard,
  type SavedCardsData,
  type SetDefaultCardData,
} from "@/graphql/cards";
import { graphql } from "@/lib/graphql";

// The buyer's saved cards, read once and shared by the home pocket and the cards view. null while they load; a guest
// has none.
export function useSavedCards(hasAccount: boolean) {
  const [cards, setCards] = useState<SavedCard[] | null>(hasAccount ? null : []);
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
      else toast.success(`${brandName(card.brand)} ending ${card.last4} now pays first`);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Could not change the card.");
    } finally {
      setPending(null);
    }
  }, []);

  const add = useCallback((card: SavedCard) => setCards((list) => [...(list ?? []).filter((c) => c.id !== card.id), card]), []);

  return { cards, failed, pending, change, add };
}
export type SavedCards = ReturnType<typeof useSavedCards>;
