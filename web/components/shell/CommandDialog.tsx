"use client";

import { useTheme } from "next-themes";
import { useRouter } from "next/navigation";
import { useId, useState } from "react";
import { ArrowRight, Moon, Search, Sun, type Icon } from "@/components/icons";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import { findCustomers } from "@/lib/ops/customerSearch";
import { cn } from "@/lib/utils";
import type { CommandSearch } from "./CommandMenu";
import type { NavItem } from "./ConsoleNav";

type Command = { id: string; label: string; icon: Icon; run: () => void };

export function CommandDialog({
  open,
  onOpenChange,
  items,
  search,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  items: NavItem[];
  search?: CommandSearch;
}) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent showCloseButton={false} className="gap-0 p-0 sm:top-[18%] sm:max-w-xl sm:translate-y-0 sm:p-0">
        <DialogTitle className="sr-only">Search and go to</DialogTitle>
        <DialogDescription className="sr-only">Type to search. Use the arrow keys to choose and Enter to open.</DialogDescription>
        <Commands items={items} search={search} close={() => onOpenChange(false)} />
      </DialogContent>
    </Dialog>
  );
}

// Lives inside the dialog, so the words typed last time are gone when it opens again.
function Commands({ items, search, close }: { items: NavItem[]; search?: CommandSearch; close: () => void }) {
  const router = useRouter();
  const { resolvedTheme, setTheme } = useTheme();
  const [text, setText] = useState("");
  const [at, setAt] = useState(0);
  const listId = useId();
  const words = text.trim();
  const dark = resolvedTheme === "dark";

  const commands: Command[] = [
    ...items.map((item): Command => ({ id: item.href, label: item.label, icon: ArrowRight, run: () => router.push(item.href) })),
    { id: "theme", label: dark ? "Use the light theme" : "Use the dark theme", icon: dark ? Sun : Moon, run: () => setTheme(dark ? "light" : "dark") },
  ].filter((command) => command.label.toLowerCase().includes(words.toLowerCase()));
  const searchLabel = search === "customers" ? "Find a customer" : search?.label;
  if (search && words) {
    const run = () => {
      if (search !== "customers") return router.push(search.href + encodeURIComponent(words));
      void findCustomers(words);
      router.push("/customers");
    };
    commands.push({ id: "search", label: `${searchLabel} “${words}”`, icon: Search, run });
  }
  const active = Math.min(at, commands.length - 1);
  const run = (command: Command | undefined) => {
    if (!command) return;
    close();
    command.run();
  };

  return (
    <>
      <div className="flex items-center gap-3 border-b px-5">
        <Search className="text-muted-foreground size-5 shrink-0" aria-hidden />
        <input
          autoFocus
          role="combobox"
          aria-expanded
          aria-controls={listId}
          aria-activedescendant={commands[active] ? `${listId}-${active}` : undefined}
          aria-label="Search and go to"
          value={text}
          onChange={(event) => {
            setText(event.target.value);
            setAt(0);
          }}
          onKeyDown={(event) => {
            if (event.nativeEvent.isComposing) return;
            if (event.key === "Enter") run(commands[active]);
            else if (event.key === "ArrowDown") setAt((active + 1) % Math.max(1, commands.length));
            else if (event.key === "ArrowUp") setAt((active - 1 + commands.length) % Math.max(1, commands.length));
            else return;
            event.preventDefault();
          }}
          placeholder={search ? `${searchLabel}, or go to a page` : "Go to a page"}
          autoComplete="off"
          spellCheck={false}
          className="placeholder:text-muted-foreground h-15 w-full bg-transparent text-base outline-none"
        />
      </div>
      <ul id={listId} role="listbox" aria-label="Results" className="max-h-80 overflow-y-auto p-2">
        {commands.map((command, i) => (
          <li
            key={command.id}
            id={`${listId}-${i}`}
            role="option"
            aria-selected={i === active}
            onPointerMove={() => setAt(i)}
            onClick={() => run(command)}
            className={cn("flex h-12 cursor-pointer items-center gap-3 rounded-2xl px-3.5 text-sm font-medium", i === active && "bg-primary text-primary-foreground")}
          >
            <command.icon className="size-4 shrink-0 opacity-70" aria-hidden />
            <span className="truncate">{command.label}</span>
          </li>
        ))}
        {commands.length === 0 && <li className="text-muted-foreground px-3.5 py-6 text-center text-sm">Nothing matches</li>}
      </ul>
    </>
  );
}
