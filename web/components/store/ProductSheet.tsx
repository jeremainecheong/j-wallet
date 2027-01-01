"use client";

import { useRef, useState } from "react";
import { OptionPicker } from "@/components/products/OptionPicker";
import { Photo } from "@/components/products/Photo";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { fewLeft, fits, priceWith, soldOut, startingChoices } from "@/lib/products/choices";
import { flightFrom, type Flight } from "@/lib/motion/fly";
import type { Product } from "@/lib/products/types";
import { cn } from "@/lib/utils";
import { Stepper } from "./Stepper";

type Props = {
  item: Product | null;
  // How many more of it can go in the basket.
  room: number;
  money: (minor: number) => string;
  onClose: () => void;
  // from is its picture on this sheet, for it to fly from.
  onAdd: (item: Product, choices: string[], quantity: number, from: Flight | null) => void;
};

// One product up close, with the usual choices already made.
export function ProductSheet({ item, onClose, ...rest }: Props) {
  // What it was stays on screen while the sheet slides away.
  const [last, setLast] = useState(item);
  if (item && item !== last) setLast(item);
  return (
    <Dialog open={item !== null} onOpenChange={(open) => !open && onClose()}>
      <DialogContent className={cn("gap-0 p-0 pt-0 pb-0 sm:p-0", last?.photo ? "md:max-w-[61rem] md:grid-cols-2" : "sm:max-w-lg")}>{last && <Sheet key={last.id} item={last} onClose={onClose} {...rest} />}</DialogContent>
    </Dialog>
  );
}

function Sheet({ item, room, money, onClose, onAdd }: Props & { item: Product }) {
  const [chosen, setChosen] = useState(() => startingChoices(item));
  const [quantity, setQuantity] = useState(1);
  const gone = soldOut(item);
  const picture = useRef<HTMLDivElement>(null);
  return (
    <>
      {item.photo && (
        <div ref={picture} className="bg-shelf aspect-[5/4] w-full overflow-clip md:aspect-auto md:h-full">
          <Photo id={item.photo} alt="" eager className="size-full bg-transparent" />
        </div>
      )}
      <div className="flex min-w-0 flex-col gap-6 p-6 pb-[max(1.5rem,env(safe-area-inset-bottom))] md:min-h-122 md:p-10">
        <DialogHeader className="text-left">
          <DialogTitle className="font-display pr-8 text-[2rem] leading-[0.95] text-balance md:text-[2.5rem]">{item.name}</DialogTitle>
          <DialogDescription className={item.description ? "text-base text-pretty" : "sr-only"}>{item.description || "Choose how you want it."}</DialogDescription>
        </DialogHeader>
        {gone ? (
          <p className="bg-vault mt-auto rounded-[0.875rem] p-4 text-center font-semibold">Sold out for now</p>
        ) : (
          <>
            <OptionPicker options={item.options} chosen={chosen} onChange={setChosen} money={money} />
            {fewLeft(item) && <p className="text-muted-foreground font-semibold">{item.stock} left</p>}
            {room > 0 ? (
              <div className="big-text:flex-col mt-auto flex items-center gap-3">
                <Stepper value={quantity} onChange={setQuantity} max={room} what={item.name} />
                <Button
                  size="xl"
                  className="min-w-0 flex-1 max-sm:px-4"
                  disabled={!fits(item, chosen)}
                  onClick={() => {
                    onAdd(item, chosen, quantity, flightFrom(picture.current?.querySelector("img")));
                    onClose();
                  }}
                >
                  Add <span className="tabular">{money(priceWith(item, chosen) * quantity)}</span>
                </Button>
              </div>
            ) : (
              <p className="bg-vault mt-auto rounded-[0.875rem] p-4 text-center font-semibold">{item.stock === null ? "That is as many as one order takes." : "The last ones are in your basket."}</p>
            )}
          </>
        )}
      </div>
    </>
  );
}
