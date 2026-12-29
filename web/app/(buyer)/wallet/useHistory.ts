"use client";

import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { ACTIVITY_QUERY, historyVariables, type ActivityData, type ActivityEntry, type ActivityVariables } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";

export type History = {
  entries: ActivityEntry[] | null;
  failed: boolean;
  hasOlder: boolean;
  loadingMore: boolean;
  more: () => Promise<void>;
};

async function read(variables: ActivityVariables, signal?: AbortSignal) {
  const { viewer } = await graphql<ActivityData, ActivityVariables>(ACTIVITY_QUERY, variables, { signal });
  return viewer?.wallet.activity ?? { entries: [], nextCursor: null };
}

// The wallet's activity, read once and shared by the views. A new version reads it again.
export function useHistory(currency: string, version: number): History {
  const [entries, setEntries] = useState<ActivityEntry[] | null>(null);
  const [cursor, setCursor] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    read(historyVariables(currency), controller.signal)
      .then((page) => {
        setEntries(page.entries);
        setCursor(page.nextCursor);
        setFailed(false);
      })
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, [currency, version]);

  const more = useCallback(async () => {
    if (!cursor) return;
    setLoadingMore(true);
    try {
      const page = await read({ ...historyVariables(currency), after: cursor });
      setEntries((list) => [...(list ?? []), ...page.entries]);
      setCursor(page.nextCursor);
    } catch {
      toast.error("Could not load older activity. Try again.");
    } finally {
      setLoadingMore(false);
    }
  }, [currency, cursor]);

  return { entries, failed, hasOlder: cursor !== null, loadingMore, more };
}
