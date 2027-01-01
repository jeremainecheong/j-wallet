"use client";

import { useState } from "react";
import { Copy, Plus, X } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Switch } from "@/components/ui/switch";
import { MAX_STRETCHES, nextStretch, toWeek, type Stretch, type Week } from "@/lib/store/hours";
import { DAY_NAMES, DAYS, type Day } from "@/lib/store/times";
import type { Range } from "@/lib/store/types";

// The week, one line a day. A lunch break is a second stretch. The form is as wide as the page beside it leaves it, so what stands
// next to what depends on its own width: a time is always wide enough to read.
export function HoursEditor({ initial, disabled }: { initial: Range[]; disabled: boolean }) {
  const [week, setWeek] = useState<Week>(() => toWeek(initial));
  const set = (day: Day, stretches: Stretch[]) => setWeek({ ...week, [day]: stretches });
  // Hours of a day that is already filled in, for the next one that opens.
  const usual = DAYS.map((day) => week[day][0]).find(Boolean);
  const first = DAYS.find((day) => week[day].length > 0);
  return (
    <div>
      <input type="hidden" name="hours" value={JSON.stringify(week)} />
      <ul className="@container divide-y">
        {DAYS.map((day) => {
          const stretches = week[day];
          const name = DAY_NAMES[day];
          return (
            <li key={day} className="flex flex-wrap items-start gap-x-4 gap-y-2 py-3">
              <label className="flex min-h-10 w-36 cursor-pointer items-center gap-3 font-medium">
                <Switch checked={stretches.length > 0} disabled={disabled} aria-label={`Open on ${name}`} onCheckedChange={(open) => set(day, open ? [nextStretch([], usual)] : [])} />
                {name}
              </label>
              <div className="grid min-w-0 basis-full grid-cols-1 gap-2 @min-[29rem]:min-w-[19rem] @min-[29rem]:flex-1 @min-[29rem]:basis-0 @min-[36rem]:min-w-[23rem]">
                {stretches.length === 0 && <p className="text-muted-foreground flex min-h-10 items-center text-sm @max-[29rem]:hidden">Closed</p>}
                {stretches.map((stretch, i) => {
                  const change = (part: Partial<Stretch>) => set(day, stretches.map((one, at) => (at === i ? { ...one, ...part } : one)));
                  const which = i ? `, stretch ${i + 1}` : "";
                  return (
                    <div key={i} className="flex items-center gap-1.5 big-text:flex-wrap">
                      <Input type="time" value={stretch.opens} disabled={disabled} required aria-label={`${name} opens${which}`} className="tabular h-10 max-w-36 min-w-0 flex-1 px-2 big-text:max-w-none big-text:basis-full @max-[41rem]:[&::-webkit-calendar-picker-indicator]:hidden @min-[41rem]:px-3" onChange={(event) => change({ opens: event.target.value })} />
                      <span className="text-muted-foreground text-sm">to</span>
                      <Input type="time" value={stretch.closes} disabled={disabled} required aria-label={`${name} closes${which}`} className="tabular h-10 max-w-36 min-w-0 flex-1 px-2 big-text:max-w-none big-text:basis-full @max-[41rem]:[&::-webkit-calendar-picker-indicator]:hidden @min-[41rem]:px-3" onChange={(event) => change({ closes: event.target.value })} />
                      {!disabled && i > 0 && (
                        <Button type="button" variant="ghost" size="icon" aria-label={`Remove this stretch on ${name}`} onClick={() => set(day, stretches.filter((_, at) => at !== i))}>
                          <X />
                        </Button>
                      )}
                      {!disabled && i === stretches.length - 1 && stretches.length < MAX_STRETCHES && (
                        <Button type="button" variant="ghost" size="icon" aria-label={`Another stretch on ${name}`} title="Closed in between, for lunch say" onClick={() => set(day, [...stretches, nextStretch(stretches)])}>
                          <Plus />
                        </Button>
                      )}
                    </div>
                  );
                })}
              </div>
              {!disabled && day === first && (
                <Button type="button" variant="ghost" size="sm" className="min-h-10 @min-[29rem]:@max-[44.5rem]:ml-36.5" onClick={() => setWeek(Object.fromEntries(DAYS.map((one) => [one, week[one].length || one === day ? stretches : []])) as Week)}>
                  <Copy /> Same on open days
                </Button>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
