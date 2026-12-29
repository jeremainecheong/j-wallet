"use client";

import { useState } from "react";
import { closeLocation, saveLocation } from "@/app/(merchant)/dashboard/locations/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { Location } from "@/lib/merchant/locations";

// Opens a location, or changes the one given.
export function LocationDialog({ location }: { location?: Location }) {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {location ? (
          <Button size="sm" variant="outline" aria-label={`Change ${location.name}`}>
            Change
          </Button>
        ) : (
          <Button>
            <Plus /> Add location
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <LocationForm location={location} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function LocationForm({ location, onDone }: { location?: Location; onDone: () => void }) {
  const [closing, setClosing] = useState(false);
  const [saved, save, saving] = useToastAction(saveLocation, ({ location: { name } }) => {
    onDone();
    return location ? "Saved" : `${name} is open`;
  });
  const [closed, close, busyClosing] = useToastAction(closeLocation, ({ location: { name } }) => {
    onDone();
    return `${name} is closed`;
  });
  const busy = saving || busyClosing;

  if (location && closing) {
    return (
      <Form action={close} className="grid gap-5">
        <DialogHeader>
          <DialogTitle>Close {location.name}?</DialogTitle>
          <DialogDescription>Nothing more can be sold there. Past orders still say they were made at {location.name}.</DialogDescription>
        </DialogHeader>
        <input type="hidden" name="id" value={location.id} />
        <FormError state={closed} />
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={() => setClosing(false)}>
            Keep it open
          </Button>
          <Button type="submit" variant="destructive" disabled={busy}>
            {busyClosing && <Loader2 className="animate-spin" />}
            Close location
          </Button>
        </DialogFooter>
      </Form>
    );
  }
  return (
    <Form action={save} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>{location ? location.name : "Add a location"}</DialogTitle>
        <DialogDescription>A name your team knows it by, and the address your customers do.</DialogDescription>
      </DialogHeader>
      <input type="hidden" name="id" value={location?.id ?? ""} />
      <div className="grid gap-2">
        <Label htmlFor="location-name">Name</Label>
        <Input id="location-name" name="name" defaultValue={location?.name} maxLength={60} autoComplete="off" placeholder="Harbour" className="h-11" required />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="location-address">Address (optional)</Label>
        <Input id="location-address" name="address" defaultValue={location?.address} maxLength={200} autoComplete="off" placeholder="14 Quay Street, Portland" className="h-11" />
      </div>
      <FormError state={saved} />
      <DialogFooter className={location ? "sm:justify-between" : undefined}>
        {location && (
          <Button type="button" variant="ghost" className="text-destructive hover:text-destructive" disabled={busy} onClick={() => setClosing(true)}>
            Close location
          </Button>
        )}
        <Button type="submit" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          {location ? "Save" : "Add location"}
        </Button>
      </DialogFooter>
    </Form>
  );
}
