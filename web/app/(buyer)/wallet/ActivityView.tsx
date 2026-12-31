"use client";

import { ChevronRight, Download, Loader2, Search } from "@/components/icons";
import { useMemo, useState } from "react";
import { ActivityRow, EmptyActivity, groupByDay } from "@/components/buyer/ActivityList";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import type { ActivityEntry } from "@/graphql/wallet";
import { ACTIVITY_FILTERS, ACTIVITY_TIMES, activityTime, filterActivity, type ActivityFilter, type ActivityTime } from "@/lib/insights";
import { cn } from "@/lib/utils";
import { Section, ViewHeader } from "./parts";
import { useFind } from "./useFind";
import type { History } from "./useHistory";

type Props = { history: History; currency: string; version: number; onOpen: (entry: ActivityEntry) => void; onStatements: () => void };

export function ActivityView({ history, currency, version, onOpen, onStatements }: Props) {
  const { entries, failed } = history;
  const [filter, setFilter] = useState<ActivityFilter>("all");
  const [search, setSearch] = useState("");
  const [time, setTime] = useState<ActivityTime>("any");
  const narrowed = filter !== "all" || search.trim() !== "" || time !== "any";
  const { from, before } = activityTime(time, new Date());
  const wanted = {
    currency,
    search: search.trim(),
    kinds: ACTIVITY_FILTERS.find(({ id }) => id === filter)?.kinds ?? undefined,
    from: from?.toISOString() ?? null,
    before: before?.toISOString() ?? null,
  };
  const find = useFind(narrowed ? wanted : null, version);
  // What is already here answers at once; the whole history takes its place a moment later.
  const nearby = useMemo(() => filterActivity(entries ?? [], filter, search, activityTime(time, new Date())), [entries, filter, search, time]);
  const shown = narrowed ? (find.entries ?? nearby) : nearby;
  const looking = narrowed && !find.entries && !find.failed;
  const { hasOlder, loadingMore, more } = narrowed ? find : history;

  return (
    <div className="space-y-6">
      <ViewHeader
        title="Activity"
        note="Everything that moved, newest first. Tap a row for its receipt."
        action={
          <Button variant="outline" size="sm" onClick={onStatements}>
            <Download /> Statements
          </Button>
        }
      />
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
                maxLength={100}
                placeholder="Search a shop, an item or an amount"
                aria-label="Search your activity"
                className="bg-card h-12 rounded-full pr-5 pl-12 [&::-webkit-search-cancel-button]:grayscale"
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
                    filter === id ? "bg-primary text-primary-foreground" : "bg-primary/6 hover:bg-primary/10",
                  )}
                >
                  {label}
                </button>
              ))}
            </div>
            <div className="flex min-h-9 items-center justify-between gap-3">
              <label className="relative inline-flex items-center">
                <span className="sr-only">When</span>
                <select
                  value={time}
                  onChange={(event) => setTime(event.target.value as ActivityTime)}
                  className={cn(
                    "focus-visible:ring-ring/50 h-9 appearance-none rounded-full pr-9 pl-4 text-sm font-medium outline-none focus-visible:ring-[3px]",
                    time === "any" ? "bg-primary/6" : "bg-primary text-primary-foreground",
                  )}
                >
                  {ACTIVITY_TIMES.map(({ id, label }) => (
                    <option key={id} value={id} className="bg-background text-foreground">
                      {label}
                    </option>
                  ))}
                </select>
                <ChevronRight className={cn("pointer-events-none absolute right-3 size-4 rotate-90", time !== "any" && "text-primary-foreground")} aria-hidden />
              </label>
              <p role="status" className="text-muted-foreground flex items-center gap-2 text-sm">
                {looking && <Loader2 className="size-4 animate-spin" aria-hidden />}
                {narrowed && (looking ? "Looking" : find.failed ? "Only recent activity" : `${shown.length}${hasOlder ? "+" : ""} found`)}
              </p>
            </div>
          </div>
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
          {shown.length === 0 && !looking && (
            <EmptyActivity title="Nothing matches">
              {hasOlder ? "Not in this part of your history. Look further back below." : "Try other words, or show everything."}
            </EmptyActivity>
          )}
          {hasOlder && (
            <Button variant="outline" size="lg" className="w-full" onClick={() => void more()} disabled={loadingMore}>
              {loadingMore && <Loader2 className="animate-spin" />}
              {narrowed ? "Look further back" : "Show older activity"}
            </Button>
          )}
        </>
      )}
    </div>
  );
}
