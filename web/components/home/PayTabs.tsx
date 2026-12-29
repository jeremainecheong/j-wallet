"use client";

import { useState } from "react";
import { cn } from "@/lib/utils";

const TABS = [
  {
    id: "rewards",
    label: "Rewards",
    title: ["Every shop's card,", "in one place."],
    body: "Stamps and money back from every jwallet shop sit together on your phone. Pay by card or from a balance and you earn either way. The free one comes off when you pay.",
    facts: ["No paper card", "No phone number to give", "No app for each shop", "See what is left to go"],
  },
  {
    id: "pay",
    label: "Pay",
    title: ["Check out without", "filling anything in."],
    body: "Scan the code on the counter and pay with your balance or a saved card. Your default is already picked, so one tap is all it takes.",
    facts: ["One tap", "Cards or balance", "Default picked", "Receipt instantly"],
  },
  {
    id: "send",
    label: "Split",
    title: ["Split the bill", "before it gets awkward."],
    body: "Split a payment evenly or by your own amounts. Everyone gets an email and pays in one tap, and you see who has.",
    facts: ["Even to the cent", "See who has paid", "One-tap reminders", "No account needed to ask"],
  },
] as const;

// The "what you get" deep dive: thin underlined text tabs, copy and four facts that change with the tab.
export function PayTabs() {
  const [active, setActive] = useState<(typeof TABS)[number]["id"]>("rewards");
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
        <h2 className="font-display mt-10 text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">
          {tab.title[0]}
          <br />
          {tab.title[1]}
        </h2>
        <p className="text-muted-foreground mt-5 max-w-md text-[1.05rem] text-pretty">{tab.body}</p>
        <ul className="mt-9 grid max-w-md grid-cols-2 gap-x-8 gap-y-4">
          {tab.facts.map((fact) => (
            <li key={fact} className="border-border/70 border-t pt-3 text-[0.95rem] font-medium">
              {fact}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
