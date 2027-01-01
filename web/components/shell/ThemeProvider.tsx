"use client";

import { ThemeProvider as NextThemesProvider } from "next-themes";
import { useSyncExternalStore, useLayoutEffect } from "react";

// How many always-light pages are on the screen: none or one, and both for a moment between two of them.
let light = 0;
const listeners = new Set<() => void>();
const count = (by: number) => {
  light += by;
  listeners.forEach((listen) => listen());
};
const subscribe = (listen: () => void) => {
  listeners.add(listen);
  return () => void listeners.delete(listen);
};

export function ThemeProvider({ children, ...props }: React.ComponentProps<typeof NextThemesProvider>) {
  const forced = useSyncExternalStore(
    subscribe,
    () => light > 0,
    () => false,
  );
  return (
    <NextThemesProvider {...props} forcedTheme={forced ? "light" : undefined}>
      {children}
    </NextThemesProvider>
  );
}

// A page that holds this is light whatever the reader's theme, and has no theme button: the homepage, whose pictures are in
// daylight. The script does it before the first paint, the effect when the page is reached from another.
export function AlwaysLight() {
  useLayoutEffect(() => {
    count(1);
    return () => count(-1);
  }, []);
  return (
    <script
      suppressHydrationWarning
      dangerouslySetInnerHTML={{ __html: `{const r=document.documentElement;r.classList.remove("dark");r.classList.add("light");r.style.colorScheme="light"}` }}
    />
  );
}
