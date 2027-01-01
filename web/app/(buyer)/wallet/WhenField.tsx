"use client";

// When money should move: now, on a date, or again and again.
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { Every } from "@/graphql/schedules";
import { isoDay, rhythm } from "@/lib/schedules";

export type When = { every: Every | "NOW"; on: string; note: string };
export const NOW: When = { every: "NOW", on: "", note: "" };

const CHOICES: [When["every"], string][] = [
  ["NOW", "Now"],
  ["ONCE", "On a date"],
  ["WEEK", "Every week"],
  ["FORTNIGHT", "Every two weeks"],
  ["MONTH", "Every month"],
];

export function WhenField({ id, value, onChange, withNote = false }: { id: string; value: When; onChange: (when: When) => void; withNote?: boolean }) {
  const { every, on, note } = value;
  const planned = every !== "NOW";
  const today = isoDay(new Date());
  return (
    <div className="grid gap-3">
      <div className="bg-primary/4 flex items-center justify-between gap-4 rounded-2xl px-4 py-2.5 text-sm">
        <label htmlFor={id}>When</label>
        <select
          id={id}
          value={every}
          onChange={(event) => onChange({ ...value, every: event.target.value as When["every"], on: on || today })}
          className="select-chevron focus-visible:ring-ring/50 -mr-2 min-w-0 appearance-none rounded-lg bg-transparent py-1 pr-8 text-right font-medium text-ellipsis outline-none focus-visible:ring-[3px]"
        >
          {CHOICES.map(([choice, label]) => (
            <option key={choice} value={choice}>
              {label}
            </option>
          ))}
        </select>
      </div>
      {planned && (
        <div className={withNote ? "grid grid-cols-2 gap-3 big-text:grid-cols-1" : "grid"}>
          <div className="grid gap-2">
            <Label htmlFor={`${id}-on`}>{every === "ONCE" ? "Date" : "First on"}</Label>
            <Input id={`${id}-on`} type="date" min={today} value={on} onChange={(event) => onChange({ ...value, on: event.target.value })} />
          </div>
          {withNote && (
            <div className="grid gap-2">
              <Label htmlFor={`${id}-note`}>For (optional)</Label>
              <Input id={`${id}-note`} value={note} maxLength={80} autoComplete="off" placeholder="Rent" onChange={(event) => onChange({ ...value, note: event.target.value })} />
            </div>
          )}
        </div>
      )}
      {planned && on && <p className="text-muted-foreground text-sm text-pretty">{rhythm(every, on)}, at 9 in the morning. Change or stop it any time.</p>}
    </div>
  );
}

// Refuses a plan without a date that is still to come; null when it is fine.
export const badDate = ({ every, on }: When) => (every !== "NOW" && (!on || on < isoDay(new Date())) ? "Pick a date from today on." : null);
export const timeZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;
