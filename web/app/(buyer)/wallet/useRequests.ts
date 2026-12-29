"use client";

import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { ASKS_QUERY, REQUESTS_QUERY, type AsksData, type MoneyAsk, type MoneyRequest, type RequestsData } from "@/graphql/requests";
import { graphql } from "@/lib/graphql";

export type Requests = {
  // Waiting for the buyer to pay; null while loading.
  incoming: MoneyRequest[] | null;
  asks: MoneyAsk[] | null;
  failed: boolean;
  hasOlder: boolean;
  loadingMore: boolean;
  more: () => Promise<void>;
  // Puts a changed ask in its place, or a new one on top.
  put: (ask: MoneyAsk) => void;
  // Takes an answered request off the list.
  drop: (id: string) => void;
};

// What people asked the buyer for and what the buyer asked others for. A new version reads it again.
export function useRequests(version: number): Requests {
  const [incoming, setIncoming] = useState<MoneyRequest[] | null>(null);
  const [asks, setAsks] = useState<MoneyAsk[] | null>(null);
  const [cursor, setCursor] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    graphql<RequestsData>(REQUESTS_QUERY, undefined, { signal: controller.signal })
      .then(({ viewer }) => {
        setIncoming(viewer?.moneyRequests ?? []);
        setAsks(viewer?.moneyAsks.entries ?? []);
        setCursor(viewer?.moneyAsks.nextCursor ?? null);
        setFailed(false);
      })
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, [version]);

  const more = useCallback(async () => {
    if (!cursor) return;
    setLoadingMore(true);
    try {
      const { viewer } = await graphql<AsksData, { after: string }>(ASKS_QUERY, { after: cursor });
      setAsks((list) => [...(list ?? []), ...(viewer?.moneyAsks.entries ?? [])]);
      setCursor(viewer?.moneyAsks.nextCursor ?? null);
    } catch {
      toast.error("Could not load older requests. Try again.");
    } finally {
      setLoadingMore(false);
    }
  }, [cursor]);

  const put = useCallback((ask: MoneyAsk) => {
    setAsks((list) => (list?.some((it) => it.id === ask.id) ? list.map((it) => (it.id === ask.id ? ask : it)) : [ask, ...(list ?? [])]));
  }, []);
  const drop = useCallback((id: string) => setIncoming((list) => list?.filter((it) => it.id !== id) ?? null), []);

  return { incoming, asks, failed, hasOlder: cursor !== null, loadingMore, more, put, drop };
}
