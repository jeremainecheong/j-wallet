"use client";

import { useState } from "react";
import { setLapsedDays } from "@/app/(merchant)/dashboard/customers/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

// A bakery misses somebody after two weeks, a hairdresser after two months.
export function LapsedDays({ days }: { days: number }) {
  const [open, setOpen] = useState(false);
  const [saved, save, saving] = useToastAction(setLapsedDays, () => {
    setOpen(false);
    return "Saved";
  });
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <button type="button" className="text-foreground focus-visible:ring-ring/50 rounded font-medium underline underline-offset-4 outline-none focus-visible:ring-[3px]">
          Change
        </button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={save} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>When has a customer stopped coming?</DialogTitle>
            <DialogDescription>A bakery notices after two weeks, a hairdresser after two months. Pick what fits your shop.</DialogDescription>
          </DialogHeader>
          <div className="grid gap-2">
            <Label htmlFor="lapsed-days">Days without a visit</Label>
            <Input id="lapsed-days" name="days" type="number" inputMode="numeric" min={7} max={365} defaultValue={days} className="h-11 w-32" required />
          </div>
          <FormError state={saved} />
          <DialogFooter>
            <Button type="submit" disabled={saving}>
              {saving && <Loader2 className="animate-spin" />}
              Save
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
