"use client";

import { useOptimistic, useState, useTransition } from "react";
import { toast } from "sonner";
import { removeItem, saveItem, setTips } from "@/app/(till)/till/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { minorToDecimal } from "@/lib/ops/format";
import type { TillItem } from "@/lib/till/types";

// Adds an item, or changes the one given.
export function ItemDialog({ currency, item }: { currency: string; item?: TillItem }) {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {item ? (
          <Button variant="ghost" size="sm" aria-label={`Change ${item.name}`}>
            Change
          </Button>
        ) : (
          <Button>
            <Plus /> Add item
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>{item ? "Change item" : "Add an item"}</DialogTitle>
          <DialogDescription>{item ? "A new price counts from the next sale. Past sales keep theirs." : "It shows on every till of this shop."}</DialogDescription>
        </DialogHeader>
        <ItemForm currency={currency} item={item} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function ItemForm({ currency, item, onDone }: { currency: string; item?: TillItem; onDone: () => void }) {
  const [saved, save, saving] = useToastAction(saveItem, ({ item: { name } }) => {
    onDone();
    return item ? "Saved" : `${name} is on the till`;
  });
  const [removed, remove, removing] = useToastAction(removeItem, () => {
    onDone();
    return "Taken off the till";
  });
  const busy = saving || removing;
  return (
    <>
      <Form action={save} className="grid gap-4">
        <input type="hidden" name="id" value={item?.id ?? ""} />
        <input type="hidden" name="currency" value={currency.toUpperCase()} />
        <div className="grid gap-2">
          <Label htmlFor="item-name">Name</Label>
          <Input id="item-name" name="name" defaultValue={item?.name} maxLength={60} autoComplete="off" placeholder="Flat white" className="h-11" required />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="item-price">Price ({currency.toUpperCase()})</Label>
          <Input
            id="item-price"
            name="price"
            defaultValue={item && minorToDecimal(String(item.price), currency.toUpperCase())}
            inputMode="decimal"
            autoComplete="off"
            placeholder="4.50"
            className="tabular h-11"
            required
          />
        </div>
        <FormError state={saved ?? removed} />
        <Button type="submit" size="lg" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          {item ? "Save" : "Add item"}
        </Button>
      </Form>
      {item && (
        <Form action={remove}>
          <input type="hidden" name="id" value={item.id} />
          <Button type="submit" variant="ghost" className="text-destructive hover:text-destructive w-full" disabled={busy}>
            {removing && <Loader2 className="animate-spin" />}
            Take off the till
          </Button>
        </Form>
      )}
    </>
  );
}

export function TipsSwitch({ on }: { on: boolean }) {
  const [shown, show] = useOptimistic(on);
  const [saving, start] = useTransition();
  return (
    <Switch
      checked={shown}
      disabled={saving}
      aria-labelledby="tips-title"
      aria-describedby="tips-text"
      onCheckedChange={(tips) =>
        start(async () => {
          show(tips);
          const done = await setTips(tips);
          if (done?.ok) toast.success(tips ? "Customers can add a tip" : "Tips are off");
          else toast.error(done?.error ?? "Something went wrong.");
        })
      }
    />
  );
}
