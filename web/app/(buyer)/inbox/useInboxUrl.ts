"use client";

import { useCallback, useMemo, useSyncExternalStore } from "react";

// What the inbox shows lives in the URL: ?to= keeps one address, ?id= is the
// open email. Back closes an email on a phone, and links from elsewhere work.
export type InboxUrl = { to: string; id: string };

const CHANGED = "jwallet:inbox";

function subscribe(onChange: () => void) {
  window.addEventListener("popstate", onChange);
  window.addEventListener(CHANGED, onChange);
  return () => {
    window.removeEventListener("popstate", onChange);
    window.removeEventListener(CHANGED, onChange);
  };
}

export function parseInboxUrl(search: string): InboxUrl {
  const params = new URLSearchParams(search);
  return { to: (params.get("to") ?? "").trim().toLowerCase(), id: params.get("id") ?? "" };
}

export function inboxPath({ to, id }: InboxUrl): string {
  const params = new URLSearchParams();
  if (to) params.set("to", to);
  if (id) params.set("id", id);
  const query = params.toString();
  return query ? `/inbox?${query}` : "/inbox";
}

export function useInboxUrl(): [InboxUrl, (next: InboxUrl) => void] {
  const search = useSyncExternalStore(
    subscribe,
    () => window.location.search,
    () => "",
  );
  const url = useMemo(() => parseInboxUrl(search), [search]);
  const go = useCallback((next: InboxUrl) => {
    window.history.pushState(null, "", inboxPath(next));
    window.dispatchEvent(new Event(CHANGED));
  }, []);
  return [url, go];
}
