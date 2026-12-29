"use client";

import { useRouter } from "next/navigation";
import { useEffect, useId, useState } from "react";
import { Search } from "@/components/icons";
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import type { SearchEntry } from "@/lib/docs/nav";
import { search } from "@/lib/docs/search";

export function DocsSearch({ entries }: { entries: SearchEntry[] }) {
  const router = useRouter();
  const listId = useId();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [at, setAt] = useState(0);
  const found = search(entries, query);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() !== "k" || !(event.metaKey || event.ctrlKey)) return;
      event.preventDefault();
      setOpen(true);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const change = (next: boolean) => {
    setOpen(next);
    if (!next) {
      setQuery("");
      setAt(0);
    }
  };
  const go = (entry: SearchEntry | undefined) => {
    if (!entry) return;
    change(false);
    router.push(entry.href);
  };
  const onKeyDown = (event: React.KeyboardEvent) => {
    if (event.key === "Enter") return go(found[at]);
    const step = event.key === "ArrowDown" ? 1 : event.key === "ArrowUp" ? -1 : 0;
    if (!step || found.length === 0) return;
    event.preventDefault();
    setAt((at + step + found.length) % found.length);
  };

  return (
    <Dialog open={open} onOpenChange={change}>
      <DialogTrigger className="text-muted-foreground hover:bg-accent bg-muted flex h-9 items-center gap-2 rounded-full px-3 text-sm transition-colors outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50 md:w-56">
        <Search className="size-4" aria-hidden />
        <span className="max-md:sr-only">Search the docs</span>
      </DialogTrigger>
      <DialogContent className="gap-0 p-0 sm:max-w-xl sm:p-0" showCloseButton={false}>
        <DialogTitle className="sr-only">Search the docs</DialogTitle>
        <DialogDescription className="sr-only">Type to find a page, an endpoint or an event.</DialogDescription>
        <div className="flex items-center gap-3 border-b px-5">
          <Search className="text-muted-foreground size-5" aria-hidden />
          <input
            autoFocus
            role="combobox"
            aria-expanded
            aria-controls={listId}
            aria-activedescendant={found[at] ? `${listId}-${at}` : undefined}
            aria-label="Search the docs"
            placeholder="A page, an endpoint, an event"
            value={query}
            onChange={(event) => {
              setQuery(event.target.value);
              setAt(0);
            }}
            onKeyDown={onKeyDown}
            className="placeholder:text-muted-foreground h-14 w-full bg-transparent text-base outline-none"
          />
        </div>
        <ul id={listId} role="listbox" aria-label="Results" className="max-h-[26rem] overflow-y-auto p-2">
          {found.map((entry, i) => (
            <li
              key={entry.href}
              id={`${listId}-${i}`}
              role="option"
              aria-selected={i === at}
              onPointerMove={() => setAt(i)}
              onClick={() => go(entry)}
              className="aria-selected:bg-accent flex cursor-pointer items-baseline justify-between gap-4 rounded-xl px-3 py-2.5"
            >
              <span className="truncate text-sm font-medium">{entry.label}</span>
              <span className="text-muted-foreground shrink-0 font-mono text-xs max-sm:hidden">{entry.detail}</span>
            </li>
          ))}
          {found.length === 0 && <li className="text-muted-foreground px-3 py-8 text-center text-sm">Nothing matches “{query}”.</li>}
        </ul>
      </DialogContent>
    </Dialog>
  );
}
