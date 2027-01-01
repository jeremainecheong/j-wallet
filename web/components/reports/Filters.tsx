"use client";

import { useRouter } from "next/navigation";
import { useId, useTransition } from "react";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import type { Location } from "@/lib/merchant/locations";
import { PERIODS, reportHref, type Period, type PeriodId } from "@/lib/reports/period";
import { CHANNELS, NOWHERE } from "@/lib/reports/view";

export type ReportQuery = { period?: string; compare?: string; from?: string; to?: string; location?: string; channel?: string; currency?: string };

const ALL = "all";

// Which days, next to which, and which part of the shop. Without locations, only which days. The choice lives in the address, so a view can be kept or sent.
export function Filters({ period, query, today, locations, currencies, currency, path, usual }: { period: Period; query: ReportQuery; today: string; locations?: Location[]; currencies: string[]; currency: string; path?: string; usual?: PeriodId }) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const id = useId();
  const go = (next: ReportQuery) => start(() => router.push(reportHref({ ...query, ...next }, path, usual), { scroll: false }));
  const custom = period.id === "custom" || query.period === "custom";

  return (
    <div className="space-y-3" aria-busy={pending}>
      <div className="flex flex-wrap items-center gap-2" role="group" aria-label="What to show">
        <Choice
          label="Period"
          value={custom ? "custom" : period.id}
          options={[...PERIODS.map(([value, text]) => [value, text] as const), ["custom", "Choose days"]]}
          onChange={(value) => go(value === "custom" ? { period: value, from: period.from, to: period.to } : { period: value, from: undefined, to: undefined })}
        />
        {locations && (
          <>
            <Choice
              label="Compare with"
              value={period.compare}
              options={[
                ["before", "Compared with before"],
                ["year", "Compared with a year ago"],
                ["none", "Not compared"],
              ]}
              onChange={(compare) => go({ compare })}
            />
            {locations.length > 0 && (
              <Choice
                label="Location"
                value={query.location ?? ALL}
                options={[[ALL, "All locations"], ...locations.map(({ id: place, name }) => [place, name] as const), [NOWHERE, "Not at a location"]]}
                onChange={(value) => go({ location: value === ALL ? undefined : value })}
              />
            )}
            <Choice
              label="Sold through"
              value={query.channel ?? ALL}
              options={[[ALL, "Everything sold"], ...Object.entries(CHANNELS)]}
              onChange={(value) => go({ channel: value === ALL ? undefined : value })}
            />
          </>
        )}
        {currencies.length > 1 && <Choice label="Currency" value={currency} options={currencies.map((c) => [c, c.toUpperCase()] as const)} onChange={(value) => go({ currency: value })} />}
        {pending && <Loader2 className="text-muted-foreground size-4 animate-spin" aria-label="Loading" />}
      </div>
      {custom && (
        <form
          key={`${period.from}${period.to}`}
          className="flex flex-wrap items-end gap-3"
          onSubmit={(event) => {
            event.preventDefault();
            const form = new FormData(event.currentTarget);
            go({ period: "custom", from: String(form.get("from")), to: String(form.get("to")) });
          }}
        >
          {(["from", "to"] as const).map((name) => (
            <label key={name} htmlFor={`${id}${name}`} className="grid gap-1.5 text-sm font-medium">
              {name === "from" ? "First day" : "Last day"}
              <Input id={`${id}${name}`} name={name} type="date" required defaultValue={period[name]} max={today} className="w-40" />
            </label>
          ))}
          <Button type="submit" variant="outline">
            Show these days
          </Button>
        </form>
      )}
    </div>
  );
}

function Choice({ label, value, options, onChange }: { label: string; value: string; options: (readonly [string, string])[]; onChange: (value: string) => void }) {
  return (
    <Select value={value} onValueChange={onChange}>
      <SelectTrigger aria-label={label} className="rounded-full pl-4 text-sm!">
        <SelectValue />
      </SelectTrigger>
      <SelectContent>
        {options.map(([id, text]) => (
          <SelectItem key={id} value={id}>
            {text}
          </SelectItem>
        ))}
      </SelectContent>
    </Select>
  );
}
