"use client";

import { Activity, CreditCard, Home, Scan, UserRound } from "@/components/icons";
import { useCallback, useSyncExternalStore } from "react";
import { cn } from "@/lib/utils";

export const WALLET_VIEWS = ["home", "activity", "cards", "account", "requests", "pots", "planned", "spending", "statements"] as const;
export type WalletView = (typeof WALLET_VIEWS)[number];

// Paying with the camera sits in the middle of the bar, under the thumb.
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

// Bottom tab bar on phones, a segmented control under the header on wider screens.
export function WalletNav({ view, onChange, onScan }: { view: WalletView; onChange: (view: WalletView) => void; onScan: () => void }) {
  return (
    <nav
      aria-label="Wallet"
      className={cn(
        "fixed inset-x-3 bottom-[max(0.75rem,env(safe-area-inset-bottom))] z-40",
        "md:static md:mb-8",
      )}
    >
      <ul className="bg-vault relative mx-auto grid max-w-lg grid-cols-5 rounded-full p-1.5 shadow-[0_18px_40px_-16px_oklch(0.15_0_0/0.7)] ring-1 ring-white/10">
        {/* One pill slides to the active tab instead of each tab lighting up on its own. */}
        <span
          aria-hidden
          className="bg-gold absolute inset-y-1.5 left-1.5 w-[calc((100%-0.75rem)/5)] rounded-full transition-transform duration-500 ease-out-expo motion-reduce:transition-none"
          style={{ transform: `translateX(${ITEMS.findIndex((item) => item.view === tabOf(view)) * 100}%)` }}
        />
        {ITEMS.map(({ view: item, label, icon: Icon }) => {
          const active = tabOf(view) === item;
          return (
            <li key={item}>
              <button
                type="button"
                aria-current={active ? "page" : undefined}
                onClick={() => (item === "scan" ? onScan() : onChange(item))}
                className={cn(
                  "focus-visible:ring-gold/60 relative z-10 flex h-13 w-full flex-col items-center justify-center gap-0.5 rounded-full text-[0.7rem] big-text:text-[0.55rem] font-medium outline-none focus-visible:ring-[3px]",
                  "md:h-10 md:flex-row md:gap-2 md:text-sm",
                  "transition-colors duration-300", active ? "text-gold-foreground" : item === "scan" ? "text-vault-foreground" : "text-vault-muted hover:text-vault-foreground",
                )}
              >
                <Icon className={item === "scan" ? "size-6 md:size-4" : "size-5 md:size-4"} aria-hidden />
                {label}
              </button>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
