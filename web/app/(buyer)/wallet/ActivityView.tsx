"use client";

import { ChevronRight, Download, Loader2, Search } from "@/components/icons";
import { useMemo, useState } from "react";
import { ActivityRow, EmptyActivity, groupByDay } from "@/components/buyer/ActivityList";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { ActivityEntry } from "@/graphql/wallet";
import { ACTIVITY_FILTERS, ACTIVITY_TIMES, activityTime, filterActivity, type ActivityFilter, type ActivityTime } from "@/lib/insights";
import { cn } from "@/lib/utils";
import { MonthSpent } from "./MonthSpent";
import { Section, Tab, ViewHeader } from "./parts";
import { useFind } from "./useFind";
import type { History } from "./useHistory";

type Props = {
  history: History;
  currency: string;
  version: number;
  onOpen: (entry: ActivityEntry) => void;
  onStatements: () => void;
  onSpending: () => void;
};

const FIELD = "h-12 rounded-[0.875rem] border border-input bg-transparent text-[0.95rem] outline-none focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring/50";


// What moved, newest first, next to what this month went on.
export function ActivityView({ history, currency, version, onOpen, onStatements, onSpending }: Props) {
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
    <Tab
      side={
        <>
          <ViewHeader
            quiet
            title="Activity"
            action={
              <Button variant="outline" size="sm" onClick={onStatements}>
                <Download /> Statements
              </Button>
            }
          />
          <MonthSpent currency={currency} version={version} onMonths={onSpending} />
        </>
      }
    >
      {failed && !entries ? (
        <Alert variant="destructive">
          <AlertTitle>Could not load your activity</AlertTitle>
          <AlertDescription>Refresh the page to try again.</AlertDescription>
        </Alert>
      ) : entries === null ? (
        <Skeleton className="h-96 rounded-[1.25rem]" />
      ) : entries.length === 0 ? (
        <EmptyActivity />
      ) : (
        <>
          <div className="space-y-3">
            <div className="flex gap-2 big-text:flex-wrap">
              <label className="relative min-w-0 flex-1 big-text:basis-full">
                <span className="sr-only">Search your activity</span>
                <Search className="text-muted-foreground pointer-events-none absolute top-1/2 left-3.5 size-5 -translate-y-1/2" aria-hidden />
                <input
                  type="search"
                  value={search}
                  onChange={(event) => setSearch(event.target.value)}
                  maxLength={100}
                  placeholder="Shop, item or amount"
                  className={cn(FIELD, "placeholder:text-muted-foreground w-full pr-3 pl-11 [&::-webkit-search-cancel-button]:grayscale")}
                />
              </label>
              <label className="relative shrink-0">
                <span className="sr-only">When</span>
                <select
                  value={time}
                  onChange={(event) => setTime(event.target.value as ActivityTime)}
                  className={cn(FIELD, "h-full appearance-none pr-9 pl-3.5 font-medium", time !== "any" && "border-primary ring-primary ring-1")}
                >
                  {ACTIVITY_TIMES.map(({ id, label }) => (
                    <option key={id} value={id} className="bg-background text-foreground">
                      {label}
                    </option>
                  ))}
                </select>
                <ChevronRight className="pointer-events-none absolute top-1/2 right-3 size-4 -translate-y-1/2 rotate-90" aria-hidden />
              </label>
            </div>
            <div className="-mx-4 flex gap-1.5 overflow-x-auto px-4 py-1 [scrollbar-width:none] lg:mx-0 lg:px-0" role="group" aria-label="Show">
              {ACTIVITY_FILTERS.map(({ id, label }) => (
                <button
                  key={id}
                  type="button"
                  aria-pressed={filter === id}
                  onClick={() => setFilter(id)}
                  className={cn(
                    "pressable focus-visible:ring-ring/50 h-9 shrink-0 rounded-full px-4 text-sm font-medium outline-none focus-visible:ring-[3px]",
                    filter === id ? "bg-primary text-primary-foreground" : "ring-foreground/12 hover:bg-accent ring-1 ring-inset",
                  )}
                >
                  {label}
                </button>
              ))}
            </div>
            <p role="status" className={cn("text-muted-foreground flex items-center gap-2 text-sm", !narrowed && "sr-only")}>
              {looking && <Loader2 className="size-4 animate-spin" aria-hidden />}
              {narrowed && (looking ? "Looking" : find.failed ? "Only recent activity" : `${shown.length}${hasOlder ? "+" : ""} found`)}
            </p>
          </div>
          {groupByDay(shown).map(([day, group], index) => (
            <div key={day} className="rise-in" style={{ "--i": Math.min(index, 4) } as React.CSSProperties}>
              <Section title={day}>
                <ul className="surface divide-y">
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
    </Tab>
  );
}
