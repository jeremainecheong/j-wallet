"use client";

import { Loader2, Search } from "@/components/icons";
import { useMemo, useState } from "react";
import { ActivityRow, EmptyActivity, groupByDay } from "@/components/buyer/ActivityList";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import type { ActivityEntry } from "@/graphql/wallet";
import { ACTIVITY_FILTERS, filterActivity, type ActivityFilter } from "@/lib/insights";
import { cn } from "@/lib/utils";
import { Section, ViewHeader } from "./parts";
import type { History } from "./useHistory";

export function ActivityView({ history, onOpen }: { history: History; onOpen: (entry: ActivityEntry) => void }) {
  const { entries, failed, hasOlder, loadingMore, more } = history;
  const [filter, setFilter] = useState<ActivityFilter>("all");
  const [search, setSearch] = useState("");
  const shown = useMemo(() => filterActivity(entries ?? [], filter, search), [entries, filter, search]);
  const narrowed = filter !== "all" || search.trim() !== "";

  return (
    <div className="space-y-6">
      <ViewHeader title="Activity" note="Everything that moved, newest first. Tap a row for its receipt." />
      {failed && !entries ? (
        <Alert variant="destructive">
          <AlertTitle>Could not load your activity</AlertTitle>
          <AlertDescription>Refresh the page to try again.</AlertDescription>
        </Alert>
      ) : entries === null ? (
        <Skeleton className="h-96 rounded-3xl" />
      ) : entries.length === 0 ? (
        <EmptyActivity />
      ) : (
        <>
          <div className="space-y-3">
            <div className="relative">
              <Search className="text-muted-foreground pointer-events-none absolute top-1/2 left-4.5 size-5 -translate-y-1/2" aria-hidden />
              <Input
                type="search"
                value={search}
                onChange={(event) => setSearch(event.target.value)}
                placeholder="Search a shop, a person or an amount"
                aria-label="Search your activity"
                className="bg-card h-12 rounded-full pr-5 pl-12"
              />
            </div>
            <div className="-mx-4 flex gap-2 overflow-x-auto px-4 py-1 [scrollbar-width:none]" role="group" aria-label="Show">
              {ACTIVITY_FILTERS.map(({ id, label }) => (
                <button
                  key={id}
                  type="button"
                  aria-pressed={filter === id}
                  onClick={() => setFilter(id)}
                  className={cn(
                    "pressable focus-visible:ring-ring/50 h-9 shrink-0 rounded-full px-4 text-sm font-medium outline-none focus-visible:ring-[3px]",
                    filter === id ? "bg-foreground text-background" : "bg-foreground/6 hover:bg-foreground/10",
                  )}
                >
                  {label}
                </button>
              ))}
            </div>
          </div>
          <p role="status" className="sr-only">
            {narrowed ? `${shown.length} found` : ""}
          </p>
          {groupByDay(shown).map(([day, group], index) => (
            <div key={day} className="rise-in" style={{ "--i": Math.min(index, 4) } as React.CSSProperties}>
              <Section title={day}>
                <ul className="surface divide-y px-4">
                  {group.map((entry, i) => (
                    <ActivityRow key={entry.id} entry={entry} onOpen={onOpen} i={i} />
                  ))}
                </ul>
              </Section>
            </div>
          ))}
          {shown.length === 0 && (
            <EmptyActivity title="Nothing matches">
              {hasOlder ? "Try other words, or load older activity below." : "Try other words, or show everything."}
            </EmptyActivity>
          )}
          {hasOlder && (
            <Button variant="outline" size="lg" className="w-full" onClick={() => void more()} disabled={loadingMore}>
              {loadingMore && <Loader2 className="animate-spin" />}
              Show older activity
            </Button>
          )}
        </>
      )}
    </div>
  );
}
