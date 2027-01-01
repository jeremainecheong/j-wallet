"use client";

import { ThemeProvider as NextThemesProvider } from "next-themes";
import { useSyncExternalStore, useLayoutEffect } from "react";

// How many always-burgundy pages are on the screen: none or one, and both for a moment between two of them.
let burgundy = 0;
const listeners = new Set<() => void>();
const count = (by: number) => {
  burgundy += by;
  listeners.forEach((listen) => listen());
};
const subscribe = (listen: () => void) => {
  listeners.add(listen);
  return () => void listeners.delete(listen);
};

export function ThemeProvider({ children, ...props }: React.ComponentProps<typeof NextThemesProvider>) {
  const forced = useSyncExternalStore(
    subscribe,
    () => burgundy > 0,
    () => false,
  );
  return (
    <NextThemesProvider {...props} forcedTheme={forced ? "dark" : undefined}>
      {children}
    </NextThemesProvider>
  );
}

// A page that holds this is burgundy whatever the reader's theme, and has no theme button: the homepage and the wallet, which
// are the leather and the cards. The script does it before the first paint, the effect when the page is reached from another.
export function AlwaysBurgundy() {
  useLayoutEffect(() => {
    count(1);
    return () => count(-1);
  }, []);
  return (
    <script
      suppressHydrationWarning
      dangerouslySetInnerHTML={{ __html: `{const r=document.documentElement;r.classList.remove("light");r.classList.add("dark");r.style.colorScheme="dark"}` }}
    />
  );
}
