"use client";

import { useState } from "react";
import { archiveTaxRate, saveTaxRate, saveTaxSettings } from "@/app/(merchant)/dashboard/settings/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { CardContent, CardFooter } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { NO_RATE, percent, type TaxRate, type TaxSettings } from "@/lib/tax";

export function SalesTax({ tax, mayEdit }: { tax: TaxSettings; mayEdit: boolean }) {
  return (
    <>
      <CardContent className="space-y-4">
        {tax.rates.length > 0 && (
          <ul className="divide-y border-y">
            {tax.rates.map((rate) => (
              <li key={rate.id} className="flex items-center gap-3 py-2.5">
                <span className="flex min-w-0 flex-1 flex-wrap items-center gap-x-2 gap-y-1">
                  <span className="font-medium break-words">{rate.name}</span>
                  <span className="tabular text-muted-foreground">{percent(rate.percent_ppm)}</span>
                  {rate.id === tax.default_rate && <Badge variant="secondary">Usual rate</Badge>}
                </span>
                {mayEdit && <RateDialog rate={rate} />}
              </li>
            ))}
          </ul>
        )}
        {mayEdit ? (
          <RateDialog />
        ) : (
          <p className="text-muted-foreground text-sm">
            {tax.rates.length === 0 ? "This shop does not charge sales tax." : tax.inclusive ? "Prices already include it." : "It is added to prices at the till."} Owners and admins can change it.
          </p>
        )}
      </CardContent>
      {mayEdit && tax.rates.length > 0 && (
        <CardFooter className="border-t pt-6">
          <SettingsForm key={JSON.stringify(tax)} tax={tax} />
        </CardFooter>
      )}
    </>
  );
}

function SettingsForm({ tax }: { tax: TaxSettings }) {
  const [state, action, pending] = useToastAction(saveTaxSettings, "Saved");
  return (
    <Form action={action} className="grid w-full gap-6">
      <div className="grid gap-6 sm:grid-cols-2">
        <div className="grid content-start gap-2">
          <Label htmlFor="tax-usual">Usual rate</Label>
          <Select name="defaultRate" defaultValue={tax.default_rate ?? NO_RATE}>
            <SelectTrigger id="tax-usual" className="w-full" aria-describedby="tax-usual-hint">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {tax.rates.map((rate) => (
                <SelectItem key={rate.id} value={rate.id}>
                  {rate.name} {percent(rate.percent_ppm)}
                </SelectItem>
              ))}
              <SelectItem value={NO_RATE}>None, only items I choose</SelectItem>
            </SelectContent>
          </Select>
          <p id="tax-usual-hint" className="text-muted-foreground text-sm">
            For everything that has no rate of its own.
          </p>
        </div>
        <div className="grid content-start gap-2">
          <Label htmlFor="tax-number">Tax number</Label>
          <Input id="tax-number" name="number" defaultValue={tax.number} maxLength={40} autoComplete="off" aria-describedby="tax-number-hint" />
          <p id="tax-number-hint" className="text-muted-foreground text-sm">
            Printed on receipts. Leave it empty if you have none.
          </p>
        </div>
      </div>
      <fieldset className="grid gap-3">
        <legend className="mb-3 text-sm font-medium">The prices on your items</legend>
        <RadioGroup name="inclusive" defaultValue={String(tax.inclusive)} className="grid gap-3 sm:grid-cols-2">
          <PriceChoice value="true" title="Include the tax" text="A $20.00 candle costs $20.00." />
          <PriceChoice value="false" title="Come before tax" text="The till adds it on top when you charge." />
        </RadioGroup>
        <p className="text-muted-foreground text-sm">Payment links and amounts you send always include the tax, so buyers pay what they were told.</p>
      </fieldset>
      <FormError state={state} />
      <Button type="submit" variant="outline" className="w-fit" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        Save
      </Button>
    </Form>
  );
}

function PriceChoice({ value, title, text }: { value: string; title: string; text: string }) {
  const id = `tax-inclusive-${value}`;
  return (
    <Label htmlFor={id} className="has-[[data-state=checked]]:border-primary has-[[data-state=checked]]:bg-accent flex cursor-pointer items-start gap-3 rounded-[1.25rem] border p-4 font-normal">
      <RadioGroupItem id={id} value={value} className="mt-0.5" />
      <span className="grid gap-1">
        <span className="font-medium">{title}</span>
        <span className="text-muted-foreground">{text}</span>
      </span>
    </Label>
  );
}

// Adds a rate, or changes the one given.
function RateDialog({ rate }: { rate?: TaxRate }) {
  const [open, setOpen] = useState(false);
  const close = () => setOpen(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {rate ? (
          <Button variant="ghost" size="sm" aria-label={`Change ${rate.name}`}>
            Change
          </Button>
        ) : (
          <Button variant="outline">
            <Plus /> Add a rate
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>{rate ? "Change rate" : "Add a rate"}</DialogTitle>
          <DialogDescription>{rate ? "It counts from the next sale. Past sales keep the tax they were charged." : "The name is what customers see on their receipt."}</DialogDescription>
        </DialogHeader>
        <RateForm rate={rate} onDone={close} />
      </DialogContent>
    </Dialog>
  );
}

function RateForm({ rate, onDone }: { rate?: TaxRate; onDone: () => void }) {
  const [saved, save, saving] = useToastAction(saveTaxRate, () => {
    onDone();
    return "Saved";
  });
  const [stopped, stop, stopping] = useToastAction(archiveTaxRate, () => {
    onDone();
    return "No longer charged";
  });
  const busy = saving || stopping;
  return (
    <>
      <Form action={save} className="grid gap-4">
        <input type="hidden" name="id" value={rate?.id ?? ""} />
        <div className="grid gap-2">
          <Label htmlFor="tax-name">Name</Label>
          <Input id="tax-name" name="name" defaultValue={rate?.name} maxLength={40} autoComplete="off" placeholder="Sales tax" className="h-11" required />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="tax-percent">Percent</Label>
          <Input
            id="tax-percent"
            name="percent"
            defaultValue={rate && String(rate.percent_ppm / 10_000)}
            inputMode="decimal"
            autoComplete="off"
            placeholder="8.875"
            className="tabular h-11"
            required
          />
        </div>
        <FormError state={saved ?? stopped} />
        <Button type="submit" size="lg" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          {rate ? "Save" : "Add rate"}
        </Button>
      </Form>
      {rate && (
        <Form action={stop}>
          <input type="hidden" name="id" value={rate.id} />
          <Button type="submit" variant="ghost" className="text-destructive hover:text-destructive w-full" disabled={busy}>
            {stopping && <Loader2 className="animate-spin" />}
            Stop charging it
          </Button>
        </Form>
      )}
    </>
  );
}
