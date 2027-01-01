"use client";

import { useEffect, useState } from "react";
import { lazily, SheetMissing } from "@/components/app/lazily";
import { Search } from "@/components/icons";
import type { NavItem } from "./ConsoleNav";

// Where typed words can be looked up, such as "Find an order" at /dashboard?q=.
// "customers" is the console's search for people, whose words never go in an address.
export type CommandSearch = { label: string; href: string } | "customers";

const CommandDialog = lazily(() => import("./CommandDialog").then((m) => m.CommandDialog), { missing: SheetMissing });

// The console's quick menu: Cmd+K or Ctrl+K anywhere, or this button. The dialog loads the first time it opens.
export function CommandMenu({ items, search, compact }: { items: NavItem[]; search?: CommandSearch; compact?: boolean }) {
  const [open, setOpen] = useState(false);
  const [used, setUsed] = useState(false);
  const show = () => {
    setUsed(true);
    setOpen(true);
  };

  useEffect(() => {
    // The shell draws one button for the phone and one for the sidebar; only one of them listens.
    if (compact) return;
    const key = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() !== "k" || !(event.metaKey || event.ctrlKey) || event.shiftKey || event.altKey) return;
      event.preventDefault();
      setUsed(true);
      setOpen((now) => !now);
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [compact]);

  return (
    <>
      {compact ? (
        <button type="button" onClick={show} aria-label="Search and go to" className="grid size-9 place-items-center rounded-full outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50">
          <Search className="size-4.5" aria-hidden />
        </button>
      ) : (
        <button
          type="button"
          onClick={show}
          aria-keyshortcuts="Meta+K Control+K"
          className="text-sidebar-foreground/70 hover:text-sidebar-foreground flex h-10 w-full items-center gap-2.5 rounded-xl bg-foreground/5 px-3.5 text-sm outline-none hover:bg-foreground/8 focus-visible:ring-[3px] focus-visible:ring-ring/50"
        >
          <Search className="size-4" aria-hidden /> Search
          <kbd className="ml-auto rounded-md bg-foreground/8 px-1.5 py-0.5 font-sans text-xs">⌘K</kbd>
        </button>
      )}
      {used && <CommandDialog open={open} onOpenChange={setOpen} items={items} search={search} />}
    </>
  );
}
