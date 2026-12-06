"use client";

import { Activity, CreditCard, Home, UserRound } from "lucide-react";
import { useCallback, useSyncExternalStore } from "react";
import { cn } from "@/lib/utils";

export const WALLET_VIEWS = ["home", "activity", "cards", "account"] as const;
export type WalletView = (typeof WALLET_VIEWS)[number];

const ITEMS = [
  { view: "home", label: "Home", icon: Home },
  { view: "activity", label: "Activity", icon: Activity },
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

// Bottom tab bar on phones, a segmented control under the header on wider screens.
export function WalletNav({ view, onChange }: { view: WalletView; onChange: (view: WalletView) => void }) {
  return (
    <nav
      aria-label="Wallet"
      className={cn(
        "bg-background/90 fixed inset-x-0 bottom-0 z-40 border-t pb-[env(safe-area-inset-bottom)] backdrop-blur",
        "md:static md:mb-8 md:border-0 md:bg-transparent md:pb-0 md:backdrop-blur-none",
      )}
    >
      <ul className="mx-auto grid max-w-lg grid-cols-4 md:bg-muted md:gap-1 md:rounded-full md:p-1">
        {ITEMS.map(({ view: item, label, icon: Icon }) => {
          const active = view === item;
          return (
            <li key={item}>
              <button
                type="button"
                aria-current={active ? "page" : undefined}
                onClick={() => onChange(item)}
                className={cn(
                  "focus-visible:ring-ring/50 flex h-16 w-full flex-col items-center justify-center gap-1 text-xs font-medium outline-none focus-visible:ring-[3px]",
                  "md:h-9 md:flex-row md:gap-2 md:rounded-full md:text-sm",
                  active
                    ? "text-primary md:bg-card md:text-foreground md:shadow-sm"
                    : "text-muted-foreground hover:text-foreground",
                )}
              >
                <Icon className="size-5 md:size-4" strokeWidth={active ? 2.25 : 1.75} aria-hidden />
                {label}
              </button>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
