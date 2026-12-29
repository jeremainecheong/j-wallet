"use client";

import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { FIND_ACTIVITY_QUERY, type FindActivityData, type FindActivityVariables } from "@/graphql/statements";
import type { ActivityEntry } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";

const PAGE = 30;
// Something rare may be years back: ask on a few times before leaving it to the person.
const LOOKS = 4;

type Found = { asked: string; entries: ActivityEntry[]; cursor: string | null; failed: boolean };

async function look(wanted: FindActivityVariables, after: string | null, signal?: AbortSignal) {
  const entries: ActivityEntry[] = [];
  let cursor = after;
  for (let i = 0; i < LOOKS; i++) {
    const { viewer } = await graphql<FindActivityData, FindActivityVariables>(FIND_ACTIVITY_QUERY, { ...wanted, first: PAGE, after: cursor }, { signal });
    const page = viewer?.wallet.activity;
    entries.push(...(page?.entries ?? []));
    cursor = page?.nextCursor ?? null;
    if (!cursor || entries.length >= PAGE / 2) break;
  }
  return { entries, cursor };
}

// Everything in the wallet that fits, however old, a page at a time. Null wanted: nothing is being looked for.
export function useFind(wanted: FindActivityVariables | null, version: number) {
  const [found, setFound] = useState<Found | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const asked = wanted ? JSON.stringify([wanted, version]) : "";

  useEffect(() => {
    if (!asked) return;
    const [now] = JSON.parse(asked) as [FindActivityVariables];
    const controller = new AbortController();
    // After the last letter, not after each.
    const timer = setTimeout(() => {
      look(now, null, controller.signal)
        .then((page) => setFound({ asked, ...page, failed: false }))
        .catch(() => !controller.signal.aborted && setFound({ asked, entries: [], cursor: null, failed: true }));
    }, 250);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [asked]);

  const current = found?.asked === asked ? found : null;
  const cursor = current?.cursor ?? null;
  const more = useCallback(async () => {
    if (!cursor) return;
    setLoadingMore(true);
    try {
      const [now] = JSON.parse(asked) as [FindActivityVariables];
      const page = await look(now, cursor);
      setFound((list) => (list?.asked === asked ? { ...list, entries: [...list.entries, ...page.entries], cursor: page.cursor } : list));
    } catch {
      toast.error("Could not look further back. Try again.");
    } finally {
      setLoadingMore(false);
    }
  }, [asked, cursor]);

  return { entries: current && !current.failed ? current.entries : null, failed: current?.failed ?? false, hasOlder: cursor !== null, loadingMore, more };
}
