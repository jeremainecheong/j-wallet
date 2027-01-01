"use client";

import { useSyncExternalStore } from "react";
import { saveTimeZone } from "@/app/(merchant)/dashboard/reports/actions";
import { Form } from "@/components/Form";
import { Clock, Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { placeName, zoneGroups } from "@/lib/reports/zones";

// Which clock the shop's days start and end by.
export function ClockForm({ timeZone, groups }: { timeZone: string; groups: ReturnType<typeof zoneGroups> }) {
  const [state, action, pending] = useToastAction(saveTimeZone, "Saved");
  const known = groups.some(({ zones }) => zones.some(({ id }) => id === timeZone));
  return (
    <Form action={action} className="grid grid-cols-1 gap-3">
      <Label htmlFor="shop-clock">Time zone</Label>
      <div className="flex gap-2">
        <select
          key={timeZone}
          id="shop-clock"
          name="timeZone"
          defaultValue={timeZone}
          aria-describedby="shop-clock-hint"
          className="border-input bg-card dark:bg-input/30 focus-visible:border-ring focus-visible:ring-ring/50 select-chevron h-10 min-w-0 flex-1 appearance-none rounded-[0.875rem] border pr-9 pl-3.5 text-base text-ellipsis shadow-xs outline-none focus-visible:ring-[3px] md:text-sm"
        >
          {!known && <option value={timeZone}>{placeName(timeZone)}</option>}
          {groups.map(({ region, zones }) => (
            <optgroup key={region} label={region}>
              {zones.map(({ id, label }) => (
                <option key={id} value={id}>
                  {label}
                </option>
              ))}
            </optgroup>
          ))}
        </select>
        <Button type="submit" variant="outline" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Save
        </Button>
      </div>
      <p id="shop-clock-hint" className="text-muted-foreground text-sm">
        Your reports start and end each day by this clock.
      </p>
      <FormError state={state} />
    </Form>
  );
}

const never = () => () => {};
const deviceZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;

// A shop starts on UTC. Offers the clock of the device it is looked at from, until one is chosen.
export function ClockHint({ timeZone }: { timeZone: string }) {
  const here = useSyncExternalStore(never, deviceZone, () => "UTC");
  const [state, action, pending] = useToastAction(saveTimeZone, "Your days now go by this clock");
  if (timeZone !== "UTC" || !here.includes("/") || here.startsWith("Etc/")) return null;
  return (
    <Form action={action} className="surface flex flex-wrap items-center gap-x-4 gap-y-3 px-5 py-4">
      <Clock className="text-muted-foreground size-5 shrink-0" aria-hidden />
      <p className="min-w-0 flex-1 basis-60 text-sm">Your days start at midnight UTC. Is your shop on {placeName(here)} time?</p>
      <input type="hidden" name="timeZone" value={here} />
      <Button type="submit" size="sm" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        Use {placeName(here)} time
      </Button>
      <FormError state={state} />
    </Form>
  );
}
