"use client";

import { useState } from "react";
import { OptionPicker } from "@/components/products/OptionPicker";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { fits, priceWith, startingChoices } from "@/lib/products/choices";
import type { Product } from "@/lib/products/types";

type Props = { item: Product | null; money: (minor: number) => string; onClose: () => void; onAdd: (item: Product, choices: string[]) => void };

// Size and milk, for an item that has them. The usual is already picked, so most sales are two taps.
export function ChooseDialog({ item, onClose, ...rest }: Props) {
  // What it was stays on screen while the sheet slides away.
  const [last, setLast] = useState(item);
  if (item && item !== last) setLast(item);
  return (
    <Dialog open={item !== null} onOpenChange={(open) => !open && onClose()}>
      <DialogContent className="sm:max-w-md">{last && <Choose key={last.id} item={last} onClose={onClose} {...rest} />}</DialogContent>
    </Dialog>
  );
}

function Choose({ item, money, onClose, onAdd }: Props & { item: Product }) {
  const [chosen, setChosen] = useState(() => startingChoices(item));
  return (
    <>
      <DialogHeader>
        <DialogTitle>{item.name}</DialogTitle>
        <DialogDescription className={item.description ? undefined : "sr-only"}>{item.description || "Choose what the customer wants."}</DialogDescription>
      </DialogHeader>
      <OptionPicker options={item.options} chosen={chosen} onChange={setChosen} money={money} />
      <Button
        size="xl"
        className="mt-2 h-14 w-full text-lg"
        disabled={!fits(item, chosen)}
        onClick={() => {
          onAdd(item, chosen);
          onClose();
        }}
      >
        Add {money(priceWith(item, chosen))}
      </Button>
    </>
  );
}
