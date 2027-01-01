"use client";

import { useId, useState } from "react";
import { removeItem, saveItem } from "@/app/(till)/till/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { minorToDecimal } from "@/lib/ops/format";
import { toDraft } from "@/lib/products/form";
import type { Product } from "@/lib/products/types";
import type { TaxSettings } from "@/lib/tax";
import { OptionsEditor } from "./OptionsEditor";
import { PhotoField } from "./PhotoField";
import { TaxChoice } from "./TaxChoice";

type Props = { currency: string; tax: TaxSettings; product?: Product; products: Product[] };

// Adds a product, or changes the one given. products is the rest of the shop's list, for headings and options to reuse.
export function ProductDialog(props: Props) {
  const { product } = props;
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        {product ? (
          <Button variant="ghost" size="sm" aria-label={`Change ${product.name}`}>
            Change
          </Button>
        ) : (
          <Button>
            <Plus /> Add item
          </Button>
        )}
      </DialogTrigger>
      <DialogContent className="sm:max-h-[88dvh]">
        <DialogHeader>
          <DialogTitle>{product ? "Change item" : "Add an item"}</DialogTitle>
          <DialogDescription>{product ? "A new price counts from the next sale. Past sales keep theirs." : "A name and a price are enough. The rest can wait."}</DialogDescription>
        </DialogHeader>
        <ProductForm {...props} onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function ProductForm({ currency, tax, product, products, onDone }: Props & { onDone: () => void }) {
  const id = useId();
  const [saved, save, saving] = useToastAction(saveItem, ({ item: { name } }) => {
    onDone();
    return product ? "Saved" : `${name} is on the till`;
  });
  const [removed, remove, removing] = useToastAction(removeItem, () => {
    onDone();
    return "No longer sold";
  });
  const [options, setOptions] = useState(() => toDraft(product?.options ?? [], currency));
  const [counted, setCounted] = useState(product?.stock != null);
  const [uploading, setUploading] = useState(false);
  const busy = saving || removing || uploading;
  const headings = [...new Set(products.map((other) => other.category).filter(Boolean))];
  return (
    <>
      <Form action={save} className="grid gap-5">
        <input type="hidden" name="id" value={product?.id ?? ""} />
        <input type="hidden" name="currency" value={currency} />
        <input type="hidden" name="options" value={JSON.stringify(options)} />
        <div className="big-text:flex-col flex gap-4">
          <PhotoField initial={product?.photo ?? null} onBusy={setUploading} />
          <div className="grid min-w-0 flex-1 gap-3">
            <div className="grid gap-2">
              <Label htmlFor={`${id}-name`}>Name</Label>
              <Input id={`${id}-name`} name="name" defaultValue={product?.name} maxLength={60} autoComplete="off" placeholder="Beeswax candle" className="h-11" required />
            </div>
            <div className="grid gap-2">
              <Label htmlFor={`${id}-price`}>Price ({currency})</Label>
              <Input
                id={`${id}-price`}
                name="price"
                defaultValue={product && minorToDecimal(String(product.price), currency)}
                inputMode="decimal"
                autoComplete="off"
                placeholder="4.50"
                className="tabular h-11"
                required
              />
            </div>
          </div>
        </div>
        <div className="grid gap-2">
          <Label htmlFor={`${id}-category`}>Heading (optional)</Label>
          <Input id={`${id}-category`} name="category" defaultValue={product?.category} maxLength={40} autoComplete="off" list={`${id}-headings`} placeholder="Home" className="h-11" />
          <datalist id={`${id}-headings`}>
            {headings.map((heading) => (
              <option key={heading} value={heading} />
            ))}
          </datalist>
        </div>
        <div className="grid gap-2">
          <Label htmlFor={`${id}-description`}>Description (optional)</Label>
          <Textarea id={`${id}-description`} name="description" defaultValue={product?.description} maxLength={280} rows={2} placeholder="Poured by hand. Burns for forty hours." />
        </div>
        <OptionsEditor value={options} onChange={setOptions} currency={currency} others={products.filter((other) => other.id !== product?.id).map((other) => other.options)} />
        <div className="bg-muted/60 grid gap-3 rounded-2xl p-4">
          <div className="flex items-center justify-between gap-4">
            <Label htmlFor={`${id}-counted`} className="leading-snug">
              Count how many are left
            </Label>
            <Switch id={`${id}-counted`} name="counted" checked={counted} onCheckedChange={setCounted} />
          </div>
          {counted && (
            <div className="flex items-center gap-3">
              <Input id={`${id}-stock`} name="stock" aria-label="How many are left" defaultValue={product?.stock ?? ""} inputMode="numeric" pattern="\d{1,6}" placeholder="12" autoComplete="off" className="bg-background tabular h-11 w-28" required />
              <input type="hidden" name="seen" value={product?.stock ?? ""} />
              <p className="text-muted-foreground text-sm text-pretty">Goes down with every sale and stops at none.</p>
            </div>
          )}
        </div>
        <div className="bg-muted/60 flex items-center justify-between gap-4 rounded-2xl p-4">
          <Label htmlFor={`${id}-online`} className="leading-snug">
            Sell it in your online store too
          </Label>
          <Switch id={`${id}-online`} name="online" defaultChecked={product?.online ?? true} />
        </div>
        {tax.rates.length > 0 && <TaxChoice chosen={product?.tax_rate} tax={tax} />}
        <FormError state={saved ?? removed} />
        <Button type="submit" size="lg" disabled={busy}>
          {saving && <Loader2 className="animate-spin" />}
          {product ? "Save" : "Add item"}
        </Button>
      </Form>
      {product && (
        <Form action={remove}>
          <input type="hidden" name="id" value={product.id} />
          <Button type="submit" variant="ghost" className="text-destructive hover:text-destructive w-full" disabled={busy}>
            {removing && <Loader2 className="animate-spin" />}
            Stop selling it
          </Button>
        </Form>
      )}
    </>
  );
}
