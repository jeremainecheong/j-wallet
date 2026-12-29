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
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { minorToDecimal } from "@/lib/ops/format";
import { percent, UNTAXED, type TaxSettings } from "@/lib/tax";
import type { TillItem } from "@/lib/till/types";

// Adds an item, or changes the one given.
export function ItemDialog({ currency, item, tax }: { currency: string; item?: TillItem; tax: TaxSettings }) {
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
        <ItemForm currency={currency} item={item} tax={tax} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function ItemForm({ currency, item, tax, onDone }: { currency: string; item?: TillItem; tax: TaxSettings; onDone: () => void }) {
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
        {tax.rates.length > 0 && <TaxChoice chosen={item?.tax_rate} tax={tax} />}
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

const USUAL = "usual";

// An item keeps to the shop's usual rate unless it is told otherwise. A rate the shop stopped using counts as the usual one.
function TaxChoice({ chosen, tax }: { chosen?: string | null; tax: TaxSettings }) {
  const usual = tax.rates.find((rate) => rate.id === tax.default_rate);
  const known = chosen === UNTAXED || tax.rates.some((rate) => rate.id === chosen);
  return (
    <div className="grid gap-2">
      <Label htmlFor="item-tax">Sales tax</Label>
      <Select name="taxRate" defaultValue={known ? chosen! : USUAL}>
        <SelectTrigger id="item-tax" className="h-11 w-full">
          <SelectValue />
        </SelectTrigger>
        <SelectContent>
          <SelectItem value={USUAL}>{usual ? `Your usual rate, ${usual.name} ${percent(usual.percent_ppm)}` : "Your usual rate, no tax"}</SelectItem>
          {tax.rates
            .filter((rate) => rate !== usual)
            .map((rate) => (
              <SelectItem key={rate.id} value={rate.id}>
                {rate.name} {percent(rate.percent_ppm)}
              </SelectItem>
            ))}
          <SelectItem value={UNTAXED}>No tax</SelectItem>
        </SelectContent>
      </Select>
    </div>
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
