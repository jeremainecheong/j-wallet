"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import { AlertCircle, ChevronLeft, ChevronRight, Download, RotateCcw } from "@/components/icons";
import { FILTER } from "@/components/merchant/filter";
import { LEAVING, useLate } from "@/components/shell/useLate";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";
import { plural, restMoney } from "@/lib/merchant/format";
import { duration, forgotten, period, periodName, toField, type Hours, type PersonReport, type Shift, type Span } from "@/lib/merchant/hours";
import type { Location } from "@/lib/merchant/locations";
import type { StaffMember, StaffRules } from "@/lib/merchant/staff";
import { cn } from "@/lib/utils";
import { ShiftDialog } from "./ShiftDialog";

const never = () => () => {};
const EVERYWHERE = "all";
const SPANS: { value: Span; label: string }[] = [
  { value: "week", label: "Week" },
  { value: "month", label: "Month" },
];

async function readHours(query: string, signal: AbortSignal): Promise<Hours> {
  const response = await fetch(`/dashboard/staff/hours/data?${query}`, { cache: "no-store", signal });
  const answer = (await response.json()) as Hours & { error?: string };
  if (!response.ok) throw new Error(answer.error);
  return answer;
}

type Props = { staff: StaffMember[]; locations: Location[]; rules: StaffRules; manage: boolean };

// A week or a month of the shop's people, on the reader's own clock.
export function HoursView({ staff, locations, rules, manage }: Props) {
  const ready = useSyncExternalStore(
    never,
    () => true,
    () => false,
  );
  const [span, setSpan] = useState<Span>("week");
  const [ago, setAgo] = useState(0);
  const [location, setLocation] = useState(EVERYWHERE);
  const [found, setFound] = useState<{ query: string; hours: Hours } | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [asked, setAsked] = useState(0);

  const range = period(new Date(), span, ago);
  const query = new URLSearchParams({ from: String(range.from), to: String(range.to), location: location === EVERYWHERE ? "" : location }).toString();
  const late = useLate(query);

  useEffect(() => {
    if (!ready) return;
    const gone = new AbortController();
    readHours(query, gone.signal)
      .then((hours) => {
        setFound({ query, hours });
        setProblem(null);
      })
      .catch((error: Error) => {
        if (!gone.signal.aborted) setProblem(error.message || "Something went wrong.");
      });
    return () => gone.abort();
  }, [ready, query, asked]);

  if (!ready) return <Skeleton className="h-[30rem] rounded-[1.75rem]" />;
  const hours = found?.query === query ? found.hours : null;
  const shown = hours ?? (late || problem ? null : found?.hours);
  const again = () => setAsked(asked + 1);
  return (
    <div className="space-y-10">
      <div className="flex flex-wrap items-center gap-3">
        <div className="flex items-center gap-2 max-sm:w-full max-sm:justify-between">
          <Button variant="outline" size="icon" className="size-11" aria-label={`The ${span} before`} onClick={() => setAgo(ago + 1)}>
            <ChevronLeft />
          </Button>
          <h2 className="min-w-40 text-center font-medium" aria-live="polite">
            {periodName(range, span)}
          </h2>
          <Button variant="outline" size="icon" className="size-11" aria-label={`The ${span} after`} disabled={ago === 0} onClick={() => setAgo(ago - 1)}>
            <ChevronRight />
          </Button>
        </div>
        <div role="group" aria-label="How long" className="inline-flex h-11 items-center gap-1">
          {SPANS.map(({ value, label }) => (
            <button
              key={value}
              type="button"
              aria-pressed={span === value}
              onClick={() => {
                setSpan(value);
                setAgo(0);
              }}
              className={FILTER}
            >
              {label}
            </button>
          ))}
        </div>
        {locations.length > 1 && (
          <Select value={location} onValueChange={setLocation}>
            <SelectTrigger aria-label="Location" className="big-text:w-full h-11! w-44">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value={EVERYWHERE}>All locations</SelectItem>
              {locations.map(({ id, name }) => (
                <SelectItem key={id} value={id}>
                  {name}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        )}
        {shown && shown.people.length > 0 && (
          <Button asChild variant="outline" className="h-11 sm:ml-auto">
            <a href={`/dashboard/staff/hours/export?${query}&day=${toField(range.from).slice(0, 10)}`} download>
              <Download /> Download
            </a>
          </Button>
        )}
      </div>
      {problem && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertTitle>{hours ? "These figures may be out of date" : "Could not load these days"}</AlertTitle>
          <AlertDescription className="gap-3">
            {problem}
            <Button variant="outline" size="sm" onClick={again}>
              <RotateCcw /> Try again
            </Button>
          </AlertDescription>
        </Alert>
      )}
      {shown ? (
        <div className={cn("space-y-10", !hours && LEAVING)} aria-busy={!hours}>
          <People people={shown.people} rules={rules} />
          {(rules.clock || shown.shifts.length > 0) && <Shifts shifts={shown.shifts} staff={staff} locations={locations} manage={manage} onChange={again} />}
        </div>
      ) : (
        !problem && <Skeleton className="h-[30rem] rounded-[1.75rem]" />
      )}
    </div>
  );
}

function People({ people, rules }: { people: PersonReport[]; rules: StaffRules }) {
  if (people.length === 0) {
    return (
      <section className="border-t px-6 py-14 text-center">
        <h3 className="font-display text-2xl">Nobody worked or sold in these days</h3>
        <p className="text-muted-foreground mx-auto mt-2 max-w-sm text-pretty">Hours appear when someone clocks in, and sales when one is paid at a till.</p>
      </section>
    );
  }
  const sum = (key: "tips_due" | "seconds") => people.reduce((total, person) => total + person[key], 0);
  const currency = people[0].currency;
  return (
    <section>
      <div className="flex flex-wrap items-baseline justify-between gap-x-8 gap-y-1 pb-4">
        <h3 className="font-display text-2xl">People</h3>
        <p className="tabular text-muted-foreground text-sm">
          {duration(sum("seconds"))} worked, {restMoney(sum("tips_due"), currency)} in tips
        </p>
      </div>
      <ul className="divide-y border-y">
        {people.map((person, i) => (
          <li key={i} className="grid gap-x-6 gap-y-3 py-4 md:grid-cols-[minmax(0,1fr)_24rem] md:items-center">
            <p className="flex min-w-0 flex-wrap items-center gap-2 font-medium break-words">
              {person.name ?? "Someone who left"}
              {person.working && <Badge variant="outline">At work</Badge>}
            </p>
            <dl className="big-text:grid-cols-1 grid grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.5fr)] gap-4 text-sm">
              <Figure label="Worked" value={person.seconds ? duration(person.seconds) : "No hours"} />
              <Figure label="Sold" value={restMoney(person.amount - person.refunded, currency)} note={plural(person.sales, "sale")} />
              <Figure label="Tips" value={restMoney(person.tips_due, currency)} note={person.tips_due !== person.tips ? `${restMoney(person.tips, currency)} on own sales` : undefined} />
            </dl>
          </li>
        ))}
      </ul>
      {!rules.clock && <p className="text-muted-foreground pt-4 text-sm">Turn on clocking in on the Till staff page to keep hours too.</p>}
    </section>
  );
}

function Figure({ label, value, note }: { label: string; value: string; note?: string }) {
  return (
    <div className="min-w-0">
      <dt className="text-muted-foreground text-xs">{label}</dt>
      <dd className="tabular mt-0.5 font-medium">{value}</dd>
      {note && <dd className="text-muted-foreground text-xs">{note}</dd>}
    </div>
  );
}

const dayOf = (seconds: number) => new Date(seconds * 1000).toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric" });
const timeOf = (seconds: number) => new Date(seconds * 1000).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });

type ShiftsProps = { shifts: Shift[]; staff: StaffMember[]; locations: Location[]; manage: boolean; onChange: () => void };

function Shifts({ shifts, staff, locations, manage, onChange }: ShiftsProps) {
  const [now] = useState(() => Date.now() / 1000);
  const place = (shift: Shift) => locations.find(({ id }) => id === shift.location)?.name;
  return (
    <section>
      <div className="flex items-center justify-between gap-4 pb-4">
        <h3 className="font-display text-2xl">Shifts</h3>
        {manage && staff.length > 0 && <ShiftDialog staff={staff} locations={locations} onChange={onChange} />}
      </div>
      {shifts.length === 0 ? (
        <p className="text-muted-foreground border-t py-5">Nobody clocked in.</p>
      ) : (
        <ul className="divide-y border-y">
          {shifts.map((shift) => (
            <li key={shift.id} className="flex items-center gap-4 py-3.5">
              <div className="min-w-0 flex-1 text-sm">
                <p className="flex flex-wrap items-center gap-2 font-medium break-words">
                  {shift.name}
                  {forgotten(shift, now) && <Badge variant="destructive">Did they go home?</Badge>}
                </p>
                <p className="text-muted-foreground tabular">
                  {dayOf(shift.started)}, {timeOf(shift.started)} to {shift.ended ? timeOf(shift.ended) : "now"}
                  {place(shift) && `, ${place(shift)}`}
                  {shift.changed && ", corrected"}
                </p>
              </div>
              <span className="tabular shrink-0 text-sm font-medium">{duration((shift.ended ?? Math.max(now, shift.started)) - shift.started)}</span>
              {manage && <ShiftDialog shift={shift} staff={staff} locations={locations} onChange={onChange} />}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
