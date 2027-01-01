"use client";

import { useEffect, useLayoutEffect } from "react";
import { holdLight, LIGHT_SCRIPT, THEME_SCRIPT, watchTheme } from "@/lib/theme";

// The first thing in the page: its script puts the reader's colours on before anything is drawn.
export function Theme() {
  useEffect(watchTheme, []);
  return <script suppressHydrationWarning dangerouslySetInnerHTML={{ __html: THEME_SCRIPT }} />;
}

// A page that holds this is light whatever the reader's theme, and has no theme button: the homepage, whose pictures are in
// daylight. The script does it before the first paint, the effect when the page is reached from another.
export function AlwaysLight() {
  useLayoutEffect(holdLight, []);
  return <script suppressHydrationWarning dangerouslySetInnerHTML={{ __html: LIGHT_SCRIPT }} />;
}
