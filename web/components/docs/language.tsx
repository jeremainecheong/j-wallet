"use client";

import { useCallback, useSyncExternalStore } from "react";
import { LANGUAGES, type Language } from "@/lib/docs/languages";

// The language the reader picked, shared by every sample on the page and kept for the next visit.
const KEY = "jwallet.docs.language";
const DEFAULT: Language = "typescript";
const listeners = new Set<() => void>();
let picked: Language | null = null;

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

function read(): Language {
  if (picked) return picked;
  let saved: string | null = null;
  try {
    saved = localStorage.getItem(KEY);
  } catch {
    // Storage can be blocked; the choice then lasts for this visit only.
  }
  picked = LANGUAGES.find(({ id }) => id === saved)?.id ?? DEFAULT;
  return picked;
}

export function useLanguage(): [Language, (language: Language) => void] {
  const language = useSyncExternalStore(subscribe, read, () => DEFAULT);
  const choose = useCallback((next: Language) => {
    picked = next;
    try {
      localStorage.setItem(KEY, next);
    } catch {
      // As above.
    }
    listeners.forEach((listener) => listener());
  }, []);
  return [language, choose];
}
