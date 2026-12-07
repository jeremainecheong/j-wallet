"use client";

import { useState } from "react";
import { cn } from "@/lib/utils";

const TABS = [
  {
    id: "pay",
    label: "Pay",
    title: ["Check out without", "filling anything in."],
    body: "Use your balance or a saved card. Your default is already picked, so one tap is all it takes.",
    facts: ["One tap", "Cards or balance", "Default picked", "Receipt instantly"],
  },
  {
    id: "send",
    label: "Send",
    title: ["Split the bill", "before it gets awkward."],
    body: "Send money to anyone with a jwallet by email. It lands in their balance straight away.",
    facts: ["By email", "Lands instantly", "No fees", "Shows in both wallets"],
  },
  {
    id: "refunds",
    label: "Refunds",
    title: ["Money back,", "right where it left."],
    body: "When a shop refunds you, it goes straight back to your wallet, and your activity shows it next to the order.",
    facts: ["Back to your wallet", "Matched to the order", "Partial or full", "Nothing to chase"],
  },
] as const;

// The "what you get" deep dive: thin underlined text tabs, copy and four facts that change with the tab.
export function PayTabs() {
  const [active, setActive] = useState<(typeof TABS)[number]["id"]>("pay");
  const tab = TABS.find((t) => t.id === active) ?? TABS[0];
  return (
    <div>
      <div role="tablist" aria-label="What jwallet does" className="border-border flex gap-8 border-b">
        {TABS.map((t) => (
          <button
            key={t.id}
            role="tab"
            type="button"
            id={`tab-${t.id}`}
            aria-selected={t.id === active}
            aria-controls="pay-tab-panel"
            onClick={() => setActive(t.id)}
            className={cn(
              "relative -mb-px pb-3 text-[0.95rem] font-medium transition-colors duration-200 outline-none",
              "after:absolute after:inset-x-0 after:-bottom-px after:h-0.5 after:origin-left after:bg-current after:transition-transform after:duration-300 after:ease-out-expo motion-reduce:after:transition-none",
              "focus-visible:ring-ring/50 rounded-sm focus-visible:ring-[3px]",
              t.id === active ? "text-foreground after:scale-x-100" : "text-muted-foreground hover:text-foreground after:scale-x-0",
            )}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div key={tab.id} id="pay-tab-panel" role="tabpanel" aria-labelledby={`tab-${tab.id}`} className="view-in">
        <h2 className="font-display mt-10 text-[2.6rem] leading-[1.05] text-balance md:text-[3.25rem]">
          {tab.title[0]}
          <br />
          {tab.title[1]}
        </h2>
        <p className="text-muted-foreground mt-5 max-w-md text-[1.05rem] text-pretty">{tab.body}</p>
        <dl className="mt-9 grid max-w-md grid-cols-2 gap-x-8 gap-y-4">
          {tab.facts.map((fact) => (
            <dt key={fact} className="border-border/70 border-t pt-3 text-[0.95rem] font-medium">
              {fact}
            </dt>
          ))}
        </dl>
      </div>
    </div>
  );
}
