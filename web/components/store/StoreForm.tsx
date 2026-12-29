"use client";

import { useId, useState, useSyncExternalStore } from "react";
import { saveStore } from "@/app/(merchant)/dashboard/store/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus, X } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { PhotoField } from "@/components/products/PhotoField";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { Location } from "@/lib/merchant/locations";
import { dayName } from "@/lib/store/times";
import type { StoreSettings } from "@/lib/store/types";
import { HoursEditor } from "./HoursEditor";

const SELECT = "select-chevron border-input bg-background focus-visible:border-ring focus-visible:ring-ring/50 h-11 w-full appearance-none rounded-xl border px-3 pr-9 text-sm outline-none focus-visible:ring-[3px] disabled:opacity-60";
const SLOTS = [5, 10, 15, 30, 60];
const AHEAD = [0, 1, 2, 3, 5, 7, 14];
const never = () => () => {};

// Everything customers see around the items, and when they can have them. store is null before the first save.
export function StoreForm({ store, locations, mayEdit }: { store: StoreSettings | null; locations: Location[]; mayEdit: boolean }) {
  const id = useId();
  const [state, save, saving] = useToastAction(saveStore, "Saved");
  const [uploading, setUploading] = useState(false);
  const [location, setLocation] = useState(store ? (store.location ?? "none") : (locations[0]?.id ?? "none"));
  const [dates, setDates] = useState(store?.closed_dates ?? []);
  const here = useSyncExternalStore(never, () => Intl.DateTimeFormat().resolvedOptions().timeZone, () => "UTC");
  const zones = useSyncExternalStore(never, allZones, () => NO_ZONES);
  const [zone, setZone] = useState(store?.time_zone ?? null);
  const place = locations.find((one) => one.id === location);
  const off = !mayEdit;
  return (
    <Form action={save} className="grid gap-6">
      <Section title="Your window" hint="What customers see first.">
        <div className="flex flex-wrap gap-6">
          <PhotoField initial={store?.photo ?? null} onBusy={setUploading} />
          <div className="grid min-w-0 flex-1 basis-64 content-start gap-4">
            {store && (
              <div className="grid gap-2">
                <Label htmlFor={`${id}-slug`}>Address</Label>
                <div className="flex items-center gap-1.5">
                  <span className="text-muted-foreground font-mono text-sm">/s/</span>
                  <Input id={`${id}-slug`} name="slug" defaultValue={store.slug} disabled={off} minLength={3} maxLength={40} autoComplete="off" autoCapitalize="none" spellCheck={false} className="h-11 font-mono" required aria-describedby={`${id}-slug-hint`} />
                </div>
                <p id={`${id}-slug-hint`} className="text-muted-foreground text-sm">
                  Links and codes you already shared stop working when this changes.
                </p>
              </div>
            )}
            <div className="grid gap-2">
              <Label htmlFor={`${id}-about`}>About your shop (optional)</Label>
              <Textarea id={`${id}-about`} name="about" defaultValue={store?.about} disabled={off} maxLength={600} rows={3} placeholder="Coffee roasted around the corner, and bread from five in the morning." />
            </div>
          </div>
        </div>
      </Section>

      <Section title="Where to pick up">
        <div className="grid gap-4 sm:grid-cols-2">
          {locations.length > 0 ? (
            <div className="grid content-start gap-2">
              <Label htmlFor={`${id}-location`}>Location</Label>
              <select id={`${id}-location`} name="location" value={location} onChange={(event) => setLocation(event.target.value)} disabled={off} className={SELECT}>
                {locations.map((one) => (
                  <option key={one.id} value={one.id}>
                    {one.name}
                  </option>
                ))}
                <option value="none">Somewhere else</option>
              </select>
            </div>
          ) : (
            <input type="hidden" name="location" value="" />
          )}
          <div className="grid content-start gap-2">
            <Label htmlFor={`${id}-address`}>{place ? "Address for customers (optional)" : "Address"}</Label>
            <Input id={`${id}-address`} name="address" defaultValue={store?.address} disabled={off} maxLength={200} autoComplete="off" placeholder={place?.address || "14 Quay Street, Portland"} className="h-11" />
          </div>
          <div className="grid gap-2 sm:col-span-2">
            <Label htmlFor={`${id}-note`}>How to pick up (optional)</Label>
            <Input id={`${id}-note`} name="pickup_note" defaultValue={store?.pickup_note} disabled={off} maxLength={280} autoComplete="off" placeholder="Walk past the queue to the shelf by the window." className="h-11" />
          </div>
        </div>
      </Section>

      <Section title="Opening hours" hint="Customers pick a time while you are open.">
        <HoursEditor initial={store?.hours ?? []} disabled={off} />
        <div className="mt-4 grid gap-4 border-t pt-5 sm:grid-cols-2">
          <div className="grid content-start gap-2">
            <Label htmlFor={`${id}-zone`}>Time zone</Label>
            <select id={`${id}-zone`} name="time_zone" value={zone ?? here} onChange={(event) => setZone(event.target.value)} disabled={off} className={SELECT}>
              {[...new Set([zone ?? here, ...zones])].map((one) => (
                <option key={one} value={one}>
                  {one.replace(/_/g, " ")}
                </option>
              ))}
            </select>
            <p className="text-muted-foreground text-sm">Your reports use it too.</p>
          </div>
          <ClosedDates id={id} dates={dates} onChange={setDates} disabled={off} />
        </div>
      </Section>

      <Section title="Pickup times" hint="Keep it to what the kitchen can do.">
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="grid content-start gap-2">
            <Label htmlFor={`${id}-prep`}>Minutes an order takes</Label>
            <Input id={`${id}-prep`} name="prep_minutes" defaultValue={store?.prep_minutes ?? 10} disabled={off} inputMode="numeric" pattern="\d{1,3}" className="tabular h-11" required />
            <p className="text-muted-foreground text-sm">Staff can change this any time on the till&apos;s Orders screen.</p>
          </div>
          <div className="grid content-start gap-2">
            <Label htmlFor={`${id}-slot`}>Offer a time every</Label>
            <select id={`${id}-slot`} name="slot_minutes" defaultValue={store?.slot_minutes ?? 15} disabled={off} className={SELECT}>
              {SLOTS.map((minutes) => (
                <option key={minutes} value={minutes}>
                  {minutes === 60 ? "Hour" : `${minutes} minutes`}
                </option>
              ))}
            </select>
          </div>
          <div className="grid content-start gap-2">
            <Label htmlFor={`${id}-limit`}>Orders for each time (optional)</Label>
            <Input id={`${id}-limit`} name="slot_limit" defaultValue={store?.slot_limit ?? ""} disabled={off} inputMode="numeric" pattern="\d{1,4}" placeholder="No limit" className="tabular h-11" />
            <p className="text-muted-foreground text-sm">A full time is no longer offered.</p>
          </div>
          <div className="grid content-start gap-2">
            <Label htmlFor={`${id}-ahead`}>Order ahead</Label>
            <select id={`${id}-ahead`} name="days_ahead" defaultValue={store?.days_ahead ?? 2} disabled={off} className={SELECT}>
              {[...new Set([...AHEAD, store?.days_ahead ?? 2])].sort((a, b) => a - b).map((days) => (
                <option key={days} value={days}>
                  {days === 0 ? "Same day only" : days === 1 ? "Up to the next day" : `Up to ${days} days`}
                </option>
              ))}
            </select>
          </div>
        </div>
      </Section>

      <FormError state={state} />
      {mayEdit ? (
        <div className="bg-background/90 sticky bottom-0 z-10 -mx-4 flex justify-end border-t px-4 py-3 backdrop-blur md:static md:mx-0 md:border-0 md:bg-transparent md:p-0">
          <Button type="submit" size="lg" disabled={saving || uploading} className="max-sm:w-full">
            {saving && <Loader2 className="animate-spin" />} {store ? "Save changes" : "Save"}
          </Button>
        </div>
      ) : (
        <p className="text-muted-foreground text-sm">Owners and admins can change this.</p>
      )}
    </Form>
  );
}

const NO_ZONES: string[] = [];
let known: string[] | undefined;
const allZones = () => (known ??= Intl.supportedValuesOf("timeZone"));

function Section({ title, hint, children }: { title: string; hint?: string; children: React.ReactNode }) {
  return (
    <Card className="surface border-0">
      <CardHeader>
        <CardTitle>
          <h2>{title}</h2>
        </CardTitle>
        {hint && <CardDescription>{hint}</CardDescription>}
      </CardHeader>
      <CardContent>{children}</CardContent>
    </Card>
  );
}

function ClosedDates({ id, dates, onChange, disabled }: { id: string; dates: string[]; onChange: (dates: string[]) => void; disabled: boolean }) {
  const [next, setNext] = useState("");
  const add = () => {
    if (next && !dates.includes(next)) onChange([...dates, next].sort());
    setNext("");
  };
  return (
    <div className="grid content-start gap-2">
      <Label htmlFor={`${id}-closed`}>Closed on (optional)</Label>
      {!disabled && (
        <div className="flex gap-2">
          <Input id={`${id}-closed`} type="date" value={next} onChange={(event) => setNext(event.target.value)} className="tabular h-11" />
          <Button type="button" variant="outline" className="h-11" disabled={!next} onClick={add}>
            <Plus /> Add
          </Button>
        </div>
      )}
      <ul className="flex flex-wrap gap-2">
        {dates.map((date) => (
          <li key={date} className="bg-muted flex items-center gap-1 rounded-full py-1 pr-1 pl-3 text-sm">
            <input type="hidden" name="closed_dates" value={date} />
            {/* Far enough from today to always read as a date. */}
            {dayName(date, "1970-01-01")}
            {!disabled && (
              <button type="button" className="hover:bg-accent grid size-7 place-items-center rounded-full" aria-label={`Open again on ${dayName(date, "1970-01-01")}`} onClick={() => onChange(dates.filter((one) => one !== date))}>
                <X className="size-3.5" />
              </button>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}
