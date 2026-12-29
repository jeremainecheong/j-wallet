"use client";

import { useState } from "react";
import { removeShift, saveShift } from "@/app/(merchant)/dashboard/staff/hours/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { fromField, toField, type Shift } from "@/lib/merchant/hours";
import type { Location } from "@/lib/merchant/locations";
import type { StaffMember } from "@/lib/merchant/staff";

type Props = { shift?: Shift; staff: StaffMember[]; locations: Location[]; onChange: () => void };

// Adds a shift someone forgot, or corrects the one given.
export function ShiftDialog({ shift, onChange, ...rest }: Props) {
  const [open, setOpen] = useState(false);
  const done = () => {
    setOpen(false);
    onChange();
  };
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {shift ? (
          <Button size="sm" variant="outline" aria-label={`Correct the shift of ${shift.name}`}>
            Correct
          </Button>
        ) : (
          <Button size="sm" variant="outline">
            <Plus /> Add a shift
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <ShiftForm shift={shift} onChange={done} {...rest} />
      </DialogContent>
    </Dialog>
  );
}

function ShiftForm({ shift, staff, locations, onChange }: Props) {
  const [asking, setAsking] = useState(false);
  const [saved, save, saving] = useToastAction(saveShift, ({ shift: { name } }) => {
    onChange();
    return `The hours of ${name} are saved`;
  });
  const [removed, remove, removing] = useToastAction(removeShift, ({ shift: { name } }) => {
    onChange();
    return `The shift of ${name} is gone`;
  });
  const busy = saving || removing;
  // The fields are on this device's clock, which jwallet cannot know.
  const send = (form: FormData) => {
    form.set("started", String(fromField(String(form.get("from")), shift?.started) ?? ""));
    form.set("ended", String(fromField(String(form.get("to")), shift?.ended) ?? ""));
    save(form);
  };
  const [now] = useState(() => toField(Date.now() / 1000));
  // A location that has closed since can no longer be chosen, only kept.
  const closed = shift?.location && !locations.some(({ id }) => id === shift.location);

  if (shift && asking) {
    return (
      <Form action={remove} className="grid gap-5">
        <DialogHeader>
          <DialogTitle>Remove this shift?</DialogTitle>
          <DialogDescription>The hours stop counting for {shift.name}, and so does their part of the tips shared in that time.</DialogDescription>
        </DialogHeader>
        <input type="hidden" name="id" value={shift.id} />
        <FormError state={removed} />
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={() => setAsking(false)}>
            Keep it
          </Button>
          <Button type="submit" variant="destructive" disabled={busy}>
            {removing && <Loader2 className="animate-spin" />}
            Remove
          </Button>
        </DialogFooter>
      </Form>
    );
  }
  return (
    <Form action={send} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>{shift ? shift.name : "Add a shift"}</DialogTitle>
        <DialogDescription>{shift ? "Correct when they worked. Tips shared in that time follow." : "For someone who forgot to clock in."}</DialogDescription>
      </DialogHeader>
      <input type="hidden" name="id" value={shift?.id ?? ""} />
      {shift ? <input type="hidden" name="staff" value={shift.staff} /> : <Choose name="staff" label="Who worked" options={staff} />}
      {closed && <input type="hidden" name="location" value={shift.location!} />}
      {locations.length > 0 && !closed && <Choose name="location" label="Where" options={locations} chosen={shift?.location ?? (locations.length === 1 ? locations[0].id : undefined)} />}
      <div className="grid gap-2">
        <Label htmlFor="shift-from">Started</Label>
        <Input id="shift-from" name="from" type="datetime-local" max={now} defaultValue={shift && toField(shift.started)} className="h-11" required />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="shift-to">Ended (leave empty while they work)</Label>
        <Input id="shift-to" name="to" type="datetime-local" max={now} defaultValue={shift?.ended ? toField(shift.ended) : ""} className="h-11" />
      </div>
      <FormError state={saved} />
      <DialogFooter className={shift ? "sm:justify-between" : undefined}>
        {shift && (
          <Button type="button" variant="ghost" className="text-destructive hover:text-destructive" disabled={busy} onClick={() => setAsking(true)}>
            Remove this shift
          </Button>
        )}
        <Button type="submit" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          Save
        </Button>
      </DialogFooter>
    </Form>
  );
}

function Choose({ name, label, options, chosen }: { name: string; label: string; options: { id: string; name: string }[]; chosen?: string }) {
  return (
    <div className="grid gap-2">
      <Label htmlFor={`shift-${name}`}>{label}</Label>
      <Select name={name} defaultValue={chosen} required>
        <SelectTrigger id={`shift-${name}`} className="h-11! w-full">
          <SelectValue placeholder="Choose" />
        </SelectTrigger>
        <SelectContent>
          {options.map((option) => (
            <SelectItem key={option.id} value={option.id}>
              {option.name}
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
    </div>
  );
}
