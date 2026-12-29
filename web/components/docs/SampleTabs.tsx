"use client";

import { Tabs } from "radix-ui";
import type { Language } from "@/lib/docs/languages";
import { CopyButton } from "./CopyButton";
import { useLanguage } from "./language";

type Pane = { id: Language; name: string; code: string; lines: React.ReactNode };

export function SampleTabs({ panes, label }: { panes: Pane[]; label: string }) {
  const [language, choose] = useLanguage();
  // Webhook handlers have no curl version, so fall back without losing the choice.
  const shown = panes.find((pane) => pane.id === language) ?? panes[0];
  return (
    <Tabs.Root value={shown.id} onValueChange={(value) => choose(value as Language)}>
      <div className="flex h-12 items-center gap-2 pr-2 pl-3">
        <Tabs.List aria-label={label} className="flex min-w-0 flex-1 gap-1 overflow-x-auto">
          {panes.map((pane) => (
            <Tabs.Trigger
              key={pane.id}
              value={pane.id}
              className="rounded-full px-3 py-1.5 text-xs font-medium whitespace-nowrap text-white/60 transition-colors outline-none hover:text-white focus-visible:ring-2 focus-visible:ring-white/60 data-[state=active]:bg-white/12 data-[state=active]:text-white"
            >
              {pane.name}
            </Tabs.Trigger>
          ))}
        </Tabs.List>
        <CopyButton key={shown.id} text={shown.code} />
      </div>
      {panes.map((pane) => (
        <Tabs.Content key={pane.id} value={pane.id} className="outline-none">
          {pane.lines}
        </Tabs.Content>
      ))}
    </Tabs.Root>
  );
}
