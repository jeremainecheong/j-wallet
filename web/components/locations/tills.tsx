"use client";

import { useState } from "react";
import { closeTill, saveTill } from "@/app/(merchant)/dashboard/locations/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { Register } from "@/lib/till/types";

// Adds a till to a location, or changes the one given. next is the name offered for a new one.
export function TillDialog({ location, till, next }: { location: string; till?: Register; next?: string }) {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {till ? (
          <Button size="sm" variant="secondary" aria-label={`Change ${till.name}`} className="max-w-full shadow-none">
            <span className="truncate">{till.name}</span>
          </Button>
        ) : (
          <Button size="sm" variant="ghost">
            <Plus /> Add till
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <TillForm location={location} till={till} next={next} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function TillForm({ location, till, next, onDone }: { location: string; till?: Register; next?: string; onDone: () => void }) {
  const [saved, save, saving] = useToastAction(saveTill, ({ till: { name } }) => {
    onDone();
    return till ? "Saved" : `${name} is ready`;
  });
  const [closed, close, closing] = useToastAction(closeTill, ({ till: { name } }) => {
    onDone();
    return `${name} is gone`;
  });
  const busy = saving || closing;
  return (
    <Form action={save} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>{till ? till.name : "Add a till"}</DialogTitle>
        <DialogDescription>Each device you sell on is a till. It asks which one it is the first time you open it.</DialogDescription>
      </DialogHeader>
      <input type="hidden" name="id" value={till?.id ?? ""} />
      <input type="hidden" name="location" value={location} />
      <div className="grid gap-2">
        <Label htmlFor="till-name">Name</Label>
        <Input id="till-name" name="name" defaultValue={till?.name ?? next} maxLength={60} autoComplete="off" className="h-11" required />
      </div>
      <FormError state={saved ?? closed} />
      <DialogFooter className={till ? "sm:justify-between" : undefined}>
        {till && (
          <Button type="submit" variant="ghost" className="text-destructive hover:text-destructive" disabled={busy} formAction={close} formNoValidate>
            {closing && <Loader2 className="animate-spin" />}
            Take it away
          </Button>
        )}
        <Button type="submit" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          {till ? "Save" : "Add till"}
        </Button>
      </DialogFooter>
    </Form>
  );
}
