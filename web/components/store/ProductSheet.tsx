"use client";

import { useState } from "react";
import { OptionPicker } from "@/components/products/OptionPicker";
import { Photo } from "@/components/products/Photo";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { fewLeft, fits, priceWith, soldOut, startingChoices } from "@/lib/products/choices";
import type { Product } from "@/lib/products/types";
import { Stepper } from "./Stepper";

type Props = {
  item: Product | null;
  // How many more of it can go in the basket.
  room: number;
  money: (minor: number) => string;
  onClose: () => void;
  onAdd: (item: Product, choices: string[], quantity: number) => void;
};

// One product up close, with the usual choices already made.
export function ProductSheet({ item, onClose, ...rest }: Props) {
  // What it was stays on screen while the sheet slides away.
  const [last, setLast] = useState(item);
  if (item && item !== last) setLast(item);
  return (
    <Dialog open={item !== null} onOpenChange={(open) => !open && onClose()}>
      <DialogContent className="sm:max-w-md">{last && <Sheet key={last.id} item={last} onClose={onClose} {...rest} />}</DialogContent>
    </Dialog>
  );
}

function Sheet({ item, room, money, onClose, onAdd }: Props & { item: Product }) {
  const [chosen, setChosen] = useState(() => startingChoices(item));
  const [quantity, setQuantity] = useState(1);
  const gone = soldOut(item);
  return (
    <>
      {item.photo && <Photo id={item.photo} alt="" eager className="aspect-[4/3] w-full rounded-2xl" />}
      <DialogHeader>
        <DialogTitle className="text-2xl">{item.name}</DialogTitle>
        <DialogDescription className={item.description ? "text-base" : "sr-only"}>{item.description || "Choose how you want it."}</DialogDescription>
        {!gone && fewLeft(item) && <p className="text-sm font-medium">{item.stock} left</p>}
      </DialogHeader>
      {gone ? (
        <p className="bg-muted rounded-2xl p-4 text-center font-medium">Sold out for now</p>
      ) : (
        <>
          <OptionPicker options={item.options} chosen={chosen} onChange={setChosen} money={money} />
          {room > 0 ? (
            <div className="big-text:flex-col mt-2 flex items-center gap-3">
              <Stepper value={quantity} onChange={setQuantity} max={room} what={item.name} />
              <Button
                size="xl"
                className="h-14 min-w-0 flex-1 text-base"
                disabled={!fits(item, chosen)}
                onClick={() => {
                  onAdd(item, chosen, quantity);
                  onClose();
                }}
              >
                Add <span className="tabular">{money(priceWith(item, chosen) * quantity)}</span>
              </Button>
            </div>
          ) : (
            <p className="bg-muted rounded-2xl p-4 text-center font-medium">{item.stock === null ? "That is as many as one order takes." : "The last ones are in your basket."}</p>
          )}
        </>
      )}
    </>
  );
}
