"use client";

import { Activity, CreditCard, Home, Scan, UserRound } from "@/components/icons";
import { useCallback, useSyncExternalStore } from "react";
import { cn } from "@/lib/utils";

export const WALLET_VIEWS = ["home", "activity", "cards", "account", "requests", "pots", "planned", "spending", "statements"] as const;
export type WalletView = (typeof WALLET_VIEWS)[number];

// Paying with the camera sits in the middle of the bar, under the thumb. At home the wallet has its own large button for it,
// so this one steps back.
const ITEMS = [
  { view: "home", label: "Home", icon: Home },
  { view: "activity", label: "Activity", icon: Activity },
  { view: "scan", label: "Scan", icon: Scan },
  { view: "cards", label: "Cards", icon: CreditCard },
  { view: "account", label: "Account", icon: UserRound },
] as const;

function readView(): WalletView {
  const view = new URLSearchParams(window.location.search).get("view");
  return (WALLET_VIEWS as readonly string[]).includes(view ?? "") ? (view as WalletView) : "home";
}

const CHANGED = "jwallet:view";

function subscribe(onChange: () => void) {
  window.addEventListener("popstate", onChange);
  window.addEventListener(CHANGED, onChange);
  return () => {
    window.removeEventListener("popstate", onChange);
    window.removeEventListener(CHANGED, onChange);
  };
}

// The wallet's current tab lives in ?view= so back/forward and shared links work.
export function useWalletView(): [WalletView, (view: WalletView) => void] {
  const view = useSyncExternalStore(subscribe, readView, () => "home" as const);
  const go = useCallback((next: WalletView) => {
    const url = next === "home" ? window.location.pathname : `${window.location.pathname}?view=${next}`;
    window.history.pushState(null, "", url);
    window.dispatchEvent(new Event(CHANGED));
    window.scrollTo({ top: 0 });
  }, []);
  return [view, go];
}

// The pot that is open, from ?view=pots&pot=<id>.
const readPot = () => new URLSearchParams(window.location.search).get("pot");

export function useOpenPot(): [string | null, (id: string | null) => void] {
  const id = useSyncExternalStore(subscribe, readPot, () => null);
  const open = useCallback((next: string | null) => {
    window.history.pushState(null, "", `${window.location.pathname}?view=pots${next ? `&pot=${encodeURIComponent(next)}` : ""}`);
    window.dispatchEvent(new Event(CHANGED));
    window.scrollTo({ top: 0 });
  }, []);
  return [id, open];
}

// Requests, pots, planned payments and spending open from Home and keep its tab lit.
const FROM_HOME: readonly WalletView[] = ["requests", "pots", "planned", "spending"];
const tabOf = (view: WalletView) => (FROM_HOME.includes(view) ? "home" : view === "statements" ? "activity" : view);

// A tab bar at the bottom of a phone, with the scanner in its middle; a line of plain tabs under the header on wider screens.
export function WalletNav({ view, onChange, onScan }: { view: WalletView; onChange: (view: WalletView) => void; onScan: () => void }) {
  return (
    <nav
      aria-label="Wallet"
      className="bg-background/90 fixed inset-x-0 bottom-0 z-40 border-t pb-[env(safe-area-inset-bottom)] backdrop-blur-xl md:static md:mb-5 md:border-t-0 md:border-b md:bg-transparent md:pb-0"
    >
      <ul className="mx-auto grid max-w-lg grid-cols-5 px-2 md:mx-0 md:flex md:max-w-none md:gap-8 md:px-0">
        {ITEMS.map(({ view: item, label, icon: Icon }) => {
          const active = tabOf(view) === item;
          const scan = item === "scan";
          return (
            <li key={item} className={scan ? cn("md:order-last md:ml-auto", view === "home" && "md:hidden") : undefined}>
              <button
                type="button"
                aria-current={active ? "page" : undefined}
                onClick={() => (scan ? onScan() : onChange(item))}
                className={cn(
                  "focus-visible:ring-ring/50 relative flex h-16 w-full flex-col items-center justify-center gap-1 rounded-xl text-xs font-medium outline-none focus-visible:ring-[3px] big-text:text-[0.55rem]",
                  "transition-colors duration-150 md:h-14 md:flex-row md:text-[0.95rem]",
                  scan
                    ? "md:bg-primary md:text-primary-foreground md:hover:bg-primary/85 md:my-2 md:h-10 md:gap-2 md:rounded-full md:px-5"
                    : active
                      ? "text-foreground md:after:bg-primary md:after:absolute md:after:inset-x-0 md:after:-bottom-px md:after:h-0.5"
                      : "text-muted-foreground hover:text-foreground",
                )}
              >
                {scan ? (
                  <span className={cn("grid size-12 place-items-center rounded-full md:size-auto md:bg-transparent", view === "home" ? "bg-white/12 text-white" : "bg-primary text-primary-foreground")}>
                    <Icon className="size-6 md:size-4.5" aria-hidden />
                  </span>
                ) : (
                  <Icon className="size-5.5 md:hidden" aria-hidden />
                )}
                <span className={scan ? "sr-only md:not-sr-only" : undefined}>{label}</span>
              </button>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
