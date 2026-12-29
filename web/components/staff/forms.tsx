"use client";

import { useState } from "react";
import { removeStaff, saveStaff } from "@/app/(merchant)/dashboard/staff/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus, RefreshCw } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { Location } from "@/lib/merchant/locations";
import { newPin, type StaffMember } from "@/lib/merchant/staff";

type Props = { person?: StaffMember; locations: Location[]; everywhere: boolean };

// Adds someone, or changes the person given. everywhere: whether they may be let work at every location.
export function StaffDialog({ person, locations, everywhere }: Props) {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {person ? (
          <Button size="sm" variant="outline" aria-label={`Change ${person.name}`}>
            Change
          </Button>
        ) : (
          <Button>
            <Plus /> Add someone
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <StaffForm person={person} locations={locations} everywhere={everywhere} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function StaffForm({ person, locations, everywhere, onDone }: Props & { onDone: () => void }) {
  const [removing, setRemoving] = useState(false);
  const [pin, setPin] = useState(() => (person ? "" : newPin()));
  const [saved, save, saving] = useToastAction(saveStaff, ({ person: { name } }) => {
    onDone();
    return pin ? `${name} can sell with the PIN ${pin}` : "Saved";
  });
  const [removed, remove, busyRemoving] = useToastAction(removeStaff, ({ person: { name } }) => {
    onDone();
    return `${name} is off the till`;
  });
  const busy = saving || busyRemoving;

  if (person && removing) {
    return (
      <Form action={remove} className="grid gap-5">
        <DialogHeader>
          <DialogTitle>Take {person.name} off the till?</DialogTitle>
          <DialogDescription>Their PIN stops working at once. What they sold keeps their name.</DialogDescription>
        </DialogHeader>
        <input type="hidden" name="id" value={person.id} />
        <FormError state={removed} />
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={() => setRemoving(false)}>
            Keep them
          </Button>
          <Button type="submit" variant="destructive" disabled={busy}>
            {busyRemoving && <Loader2 className="animate-spin" />}
            Take off the till
          </Button>
        </DialogFooter>
      </Form>
    );
  }
  return (
    <Form action={save} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>{person ? person.name : "Add someone"}</DialogTitle>
        <DialogDescription>{person ? "What they are called, and their PIN." : "Tell them their PIN. You will not see it again, but you can always set a new one."}</DialogDescription>
      </DialogHeader>
      <input type="hidden" name="id" value={person?.id ?? ""} />
      <div className="grid gap-2">
        <Label htmlFor="staff-name">Name</Label>
        <Input id="staff-name" name="name" defaultValue={person?.name} maxLength={60} autoComplete="off" placeholder="Iris" className="h-11" required />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="staff-pin">{person ? "New PIN (leave empty to keep theirs)" : "PIN, four digits"}</Label>
        <div className="flex gap-2">
          <Input
            id="staff-pin"
            name="pin"
            value={pin}
            onChange={(event) => setPin(event.target.value.replace(/\D/g, "").slice(0, 4))}
            inputMode="numeric"
            autoComplete="off"
            className="tabular h-11 text-lg tracking-[0.3em]"
            required={!person}
          />
          <Button type="button" variant="outline" size="icon" className="size-11 shrink-0" aria-label="Pick another PIN" onClick={() => setPin(newPin())}>
            <RefreshCw />
          </Button>
        </div>
      </div>
      {locations.length > 0 && (
        <fieldset className="grid gap-3">
          <legend className="mb-2 text-sm font-medium">Works at</legend>
          {locations.map((location) => (
            <Label key={location.id} className="flex items-center gap-3 font-normal">
              <Checkbox name="location" value={location.id} defaultChecked={person ? person.locations.includes(location.id) : !everywhere && locations.length === 1} className="size-5" />
              <span className="min-w-0 break-words">{location.name}</span>
            </Label>
          ))}
          {everywhere && <p className="text-muted-foreground text-sm">Choose none to let them sell everywhere.</p>}
        </fieldset>
      )}
      <FormError state={saved} />
      <DialogFooter className={person ? "sm:justify-between" : undefined}>
        {person && (
          <Button type="button" variant="ghost" className="text-destructive hover:text-destructive" disabled={busy} onClick={() => setRemoving(true)}>
            Take off the till
          </Button>
        )}
        <Button type="submit" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          {person ? "Save" : "Add"}
        </Button>
      </DialogFooter>
    </Form>
  );
}
