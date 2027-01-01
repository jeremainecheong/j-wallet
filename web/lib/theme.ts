import { useSyncExternalStore } from "react";

// Light, dark or what the device says. The choice is kept on the device, and a script puts the colours on before the first
// paint (THEME_SCRIPT). Changing them restyles every element of a page, a tenth of a second and more on a phone, so it is
// done only when they do change: opening a page never does it a second time.

export type Theme = "light" | "dark" | "system";
type Colours = "light" | "dark";

const KEY = "theme";
const DARK = "(prefers-color-scheme: dark)";

const isTheme = (value: unknown): value is Theme => value === "light" || value === "dark" || value === "system";

let chosen: Theme | null = null;
// How many always-light pages are on the screen: none or one, and both for a moment between two of them.
let lightPages = 0;
let asked = false;
const listeners = new Set<() => void>();

const isLightPage = () => lightPages > 0;

function theme(): Theme {
  if (chosen) return chosen;
  let kept: string | null = null;
  try {
    kept = localStorage.getItem(KEY);
  } catch {
    // Storage is switched off: the device decides.
  }
  return (chosen = isTheme(kept) ? kept : "system");
}

function colours(): Colours {
  if (isLightPage()) return "light";
  const now = theme();
  return now === "system" ? (matchMedia(DARK).matches ? "dark" : "light") : now;
}

function putOn(next: Colours) {
  const root = document.documentElement;
  const before = next === "dark" ? "light" : "dark";
  if (root.classList.contains(next) && !root.classList.contains(before)) return;
  // All at once: nothing fades from one to the other while its neighbours have changed already.
  const still = document.head.appendChild(document.createElement("style"));
  still.textContent = "*,*::before,*::after{transition:none!important}";
  root.classList.remove(before);
  root.classList.add(next);
  root.style.colorScheme = next;
  void getComputedStyle(document.body).color;
  setTimeout(() => still.remove(), 1);
}

// A moment later, when it is known what the page ended up as: between two always-light pages there is a moment with none.
function changed() {
  if (asked) return;
  asked = true;
  queueMicrotask(() => {
    asked = false;
    putOn(colours());
    listeners.forEach((listen) => listen());
  });
}

const subscribe = (listen: () => void) => {
  listeners.add(listen);
  return () => void listeners.delete(listen);
};

export const useTheme = () => useSyncExternalStore(subscribe, theme, () => "system" as const);
export const useColours = () => useSyncExternalStore(subscribe, colours, () => "light" as const);
export const useLightPage = () => useSyncExternalStore(subscribe, isLightPage, () => false);

export function chooseTheme(next: Theme) {
  chosen = next;
  try {
    localStorage.setItem(KEY, next);
  } catch {
    // It holds until the page is left.
  }
  changed();
}

/** For as long as a page is there that is light whatever the reader chose. Returns how to let go. */
export function holdLight() {
  lightPages += 1;
  changed();
  return () => {
    lightPages -= 1;
    changed();
  };
}

/** Follows the device and the other tabs. Returns how to stop. */
export function watchTheme() {
  const device = matchMedia(DARK);
  const otherTab = ({ key }: StorageEvent) => {
    if (key !== KEY && key !== null) return;
    chosen = null;
    changed();
  };
  device.addEventListener("change", changed);
  addEventListener("storage", otherTab);
  return () => {
    device.removeEventListener("change", changed);
    removeEventListener("storage", otherTab);
  };
}

const wear = (which: string) => `r.classList.add(${which});r.style.colorScheme=${which}`;
export const THEME_SCRIPT = `{let t;try{t=localStorage.getItem("${KEY}")}catch{}const r=document.documentElement,c=t==="light"||t==="dark"?t:matchMedia("${DARK}").matches?"dark":"light";${wear("c")}}`;
export const LIGHT_SCRIPT = `{const r=document.documentElement;r.classList.remove("dark");${wear('"light"')}}`;
