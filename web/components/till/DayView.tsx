"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import { AlertCircle, ChevronLeft, ChevronRight, RotateCcw } from "@/components/icons";
import { Headline, Stage } from "@/components/merchant/Stage";
import { LEAVING, useLate } from "@/components/shell/useLate";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";
import { plural, restMoney } from "@/lib/merchant/format";
import { TillError, tillFetch } from "@/lib/till/browser";
import { dayRange, openHours } from "@/lib/till/day";
import { registerName } from "@/lib/till/sale";
import type { Day, Register } from "@/lib/till/types";
import { cn } from "@/lib/utils";

const FRESH_MS = 20_000;
const never = () => () => {};

const WHOLE_SHOP = "all";

const hourName = (hour: number) => new Date(2026, 0, 1, hour).toLocaleTimeString("en-US", { hour: "numeric" });

// One day at the till, on the shop's own clock. Today keeps itself up to date.
// all: what every till they may see is called.
export function DayView({ shop, registers, all }: { shop: string; registers: Register[]; all: string }) {
  // Which day it is depends on the browser's clock, so the server draws nothing.
  const ready = useSyncExternalStore(
    never,
    () => true,
    () => false,
  );
  const [ago, setAgo] = useState(0);
  const [place, setPlace] = useState(WHOLE_SHOP);
  const [found, setFound] = useState<{ asked: string; day: Day } | null>(null);
  const which = `${ago} ${place}`;
  const late = useLate(which);
  const [problem, setProblem] = useState<string | null>(null);
  const [asked, setAsked] = useState(0);

  useEffect(() => {
    const gone = new AbortController();
    const read = async () => {
      const { from, to } = dayRange(new Date(), ago);
      try {
        const day = await tillFetch<Day>(shop, `/day?from=${from}&to=${to}${place === WHOLE_SHOP ? "" : `&${place}`}`, { signal: gone.signal });
        if (gone.signal.aborted) return;
        setFound({ asked: `${ago} ${place}`, day });
        setProblem(null);
      } catch (error) {
        if (!gone.signal.aborted) setProblem(error instanceof TillError ? error.message : "Something went wrong.");
      }
    };
    void read();
    const timer = ago === 0 ? setInterval(() => document.visibilityState === "visible" && void read(), FRESH_MS) : undefined;
    return () => {
      gone.abort();
      clearInterval(timer);
    };
  }, [shop, ago, place, asked]);

  if (!ready) return <Skeleton className="h-[34rem] rounded-[1.75rem]" />;
  const date = new Date(dayRange(new Date(), ago).from * 1000).toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric" });
  const day = found?.asked === which ? found.day : null;
  const shown = day ?? (late || problem ? null : found?.day);
  return (
    <div className="space-y-8">
      <div className="flex items-center justify-between gap-3 print:justify-center">
        <Button variant="outline" size="icon" className="size-11" aria-label="The day before" onClick={() => setAgo(ago + 1)}>
          <ChevronLeft />
        </Button>
        <h2 className="text-center text-lg font-semibold" aria-live="polite">
          {ago === 0 ? "Today" : ago === 1 ? "Yesterday" : date}
          {ago < 2 && <span className="text-muted-foreground block text-sm font-normal">{date}</span>}
        </h2>
        <Button variant="outline" size="icon" className="size-11" aria-label="The day after" disabled={ago === 0} onClick={() => setAgo(ago - 1)}>
          <ChevronRight />
        </Button>
      </div>
      {registers.length > 1 && <PlacePicker registers={registers} all={all} place={place} onChange={setPlace} />}
      {problem && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertTitle>{day ? "These figures may be out of date" : "Could not load this day"}</AlertTitle>
          <AlertDescription className="gap-3">
            {problem}
            <Button variant="outline" size="sm" onClick={() => setAsked(asked + 1)}>
              <RotateCcw /> Try again
            </Button>
          </AlertDescription>
        </Alert>
      )}
      {shown ? (
        <div className={cn("space-y-8", !day && LEAVING)} aria-busy={!day}>
          <Figures day={shown} />
        </div>
      ) : (
        !problem && <Skeleton className="h-[34rem] rounded-[1.75rem]" />
      )}
    </div>
  );
}

// Everything, one location or one till.
function PlacePicker({ registers, all, place, onChange }: { registers: Register[]; all: string; place: string; onChange: (place: string) => void }) {
  const locations = [...new Map(registers.flatMap((one) => (one.location ? [[one.location, one.location_name]] : [])))];
  return (
    <Select value={place} onValueChange={onChange}>
      <SelectTrigger aria-label="Which tills" className="mx-auto h-11! w-full max-w-xs">
        <SelectValue />
      </SelectTrigger>
      <SelectContent>
        <SelectItem value={WHOLE_SHOP}>{all}</SelectItem>
        {locations.length > 1 &&
          locations.map(([id, name]) => (
            <SelectItem key={id} value={`location=${id}`}>
              {name}
            </SelectItem>
          ))}
        {registers.map((one) => (
          <SelectItem key={one.id} value={`register=${one.id}`}>
            {registerName(one)}
          </SelectItem>
        ))}
      </SelectContent>
    </Select>
  );
}

function Figures({ day }: { day: Day }) {
  const money = (minor: number) => restMoney(minor, day.currency);
  return (
    <>
      <Stage aria-label="Taken" className="p-6 md:p-10">
        <Headline
          label="Taken"
          value={money(day.taken)}
          note={day.sales === 0 ? "No sales" : `${plural(day.sales, "sale")}, ${money(Math.round(day.taken / day.sales))} on average`}
        />
        <Hours hours={day.hours} money={money} />
      </Stage>

      <div className="grid gap-x-14 gap-y-10 pt-2 md:grid-cols-2">
        <section>
          <h3 className="font-display text-2xl">What you keep</h3>
          <dl className="mt-4 divide-y border-y">
            <Row label="Taken" value={money(day.taken)} />
            {day.tips > 0 && <Row label="Of which tips" value={money(day.tips)} quiet />}
            <Row label="Refunds" value={day.refunded ? `−${money(day.refunded)}` : money(0)} />
            <Row label="Fees" value={day.fees ? `−${money(day.fees)}` : money(0)} />
            {day.rewards > 0 && <Row label="Rewards you gave, not in Taken" value={money(day.rewards)} quiet />}
            {day.discounts > 0 && <Row label="Taken off with codes, not in Taken" value={money(day.discounts)} quiet />}
            <Row label="Kept" value={money(day.taken - day.refunded - day.fees)} strong />
          </dl>
          {day.taken > 0 && (
            <p className="text-muted-foreground mt-4 text-sm text-pretty">
              {money(day.from_balance)} came from jwallet balances and {money(day.from_card)} from cards.
              {day.from_prepaid > 0 && ` ${money(day.from_prepaid)} had been paid ahead, with gift cards and deals.`}
            </p>
          )}
        </section>
        <section>
          <h3 className="font-display text-2xl">Best sellers</h3>
          {day.items.length === 0 ? (
            <p className="text-muted-foreground mt-4 border-t pt-4">Nothing sold yet.</p>
          ) : (
            <ol className="mt-4 divide-y border-y">
              {day.items.slice(0, 6).map((item) => (
                <li key={item.name} className="flex items-baseline justify-between gap-4 py-3">
                  <span className="min-w-0 break-words">
                    <span className="tabular text-muted-foreground mr-2">{item.quantity} ×</span>
                    {item.name}
                  </span>
                  <span className="tabular shrink-0 font-medium">{money(item.amount)}</span>
                </li>
              ))}
            </ol>
          )}
        </section>
      </div>

      {day.people.length > 0 && (
        <section className="pt-2">
          <h3 className="font-display text-2xl">Who sold</h3>
          <ul className="mt-4 divide-y border-y">
            {day.people.map((person, i) => (
              <li key={i} className="flex items-baseline justify-between gap-4 py-3.5">
                <span className="min-w-0">
                  <span className="font-medium">{person.name ?? "Someone who left the team"}</span>
                  <span className="text-muted-foreground block text-sm">
                    {person.sales} {person.sales === 1 ? "sale" : "sales"}
                    {person.tips > 0 && `, ${money(person.tips)} in tips`}
                  </span>
                </span>
                <span className="tabular shrink-0 font-medium">{money(person.amount)}</span>
              </li>
            ))}
          </ul>
        </section>
      )}
    </>
  );
}

function Row({ label, value, quiet, strong }: { label: string; value: string; quiet?: boolean; strong?: boolean }) {
  return (
    <div className="flex justify-between gap-4 py-3">
      <dt className={quiet ? "text-muted-foreground pl-4" : strong ? "font-semibold" : undefined}>{label}</dt>
      <dd className={`tabular ${quiet ? "text-muted-foreground" : strong ? "font-semibold" : "font-medium"}`}>{value}</dd>
    </div>
  );
}

function Hours({ hours, money }: { hours: number[]; money: (minor: number) => string }) {
  const { first, hours: drawn } = openHours(hours);
  const most = Math.max(...drawn, 1);
  const best = drawn.indexOf(Math.max(...drawn));
  return (
    <div className="mt-10">
      <ul className="flex h-36 items-end gap-1.5" aria-label="Taken by the hour">
        {drawn.map((amount, i) => (
          <li key={i} className="flex h-full flex-1 items-end" title={`${hourName(first + i)}: ${money(amount)}`}>
            <span className="sr-only">{`${hourName(first + i)}: ${money(amount)}`}</span>
            <span
              aria-hidden
              className={`w-full rounded-t-lg transition-[height] duration-500 motion-reduce:transition-none ${i === best && amount > 0 ? "bg-[#f7e8ae]" : "bg-[#c3cfe0]/35"}`}
              style={{ height: `max(2px, ${(amount / most) * 100}%)` }}
            />
          </li>
        ))}
      </ul>
      <div className="text-vault-muted mt-2 flex justify-between text-xs" aria-hidden>
        <span>{hourName(first)}</span>
        {drawn[best] > 0 && <span>Busiest at {hourName(first + best)}</span>}
        <span>{hourName(first + drawn.length - 1)}</span>
      </div>
    </div>
  );
}
