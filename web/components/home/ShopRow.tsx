"use client";

import Image from "next/image";
import { useRef } from "react";
import { ArrowLeft, ArrowRight } from "@/components/icons";
import { Button } from "@/components/ui/button";

// Examples of what a shop can offer, each of them something the app does. The photographs are made up, like the shops.
const SHOPS = [
  ["homegoods", "Home goods", "Every 8th visit is free", "Someone in an apron waters a fern on the shelves of a home goods shop."],
  ["barber", "Barber", "Every 6th cut is free", "A barber cuts a customer's hair."],
  ["books", "Books", "5% back to spend next time", "A bookseller on a ladder puts a book on a high shelf."],
  ["ceramics", "Pottery studio", "Ten classes for the price of nine", "A potter shapes a bowl on the wheel."],
  ["bakery", "Bakery", "$8 off after ten visits", "A baker slides fresh loaves onto a rack."],
  ["cycles", "Bicycles", "$25 off after five services", "A mechanic trues a bicycle wheel."],
  ["florist", "Flowers", "A bouquet every week, paid monthly", "A florist ties a bouquet."],
  ["records", "Records", "5% back on every record", "Someone files a record on a shelf."],
  ["tea", "Tea", "Every 8th pouch is free", "A tea seller weighs leaves at the counter."],
  ["candles", "Candles", "Pay $50, get $55 to spend", "A candle maker pours wax into jars."],
] as const;

// One row of photographs that runs off the page on both sides. It scrolls by hand, by key, or with the two arrows.
export function ShopRow() {
  const row = useRef<HTMLUListElement>(null);
  const move = (by: number) => {
    const card = row.current?.querySelector("li");
    if (card) row.current?.scrollBy({ left: by * (card.clientWidth + 16), behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
  };
  return (
    <div>
      <div className="mx-auto flex w-full max-w-6xl justify-end gap-2 px-5 max-md:hidden">
        <Button variant="outline" size="icon" className="size-12" aria-label="Earlier shops" onClick={() => move(-1)}>
          <ArrowLeft />
        </Button>
        <Button variant="outline" size="icon" className="size-12" aria-label="More shops" onClick={() => move(1)}>
          <ArrowRight />
        </Button>
      </div>
      <ul
        ref={row}
        // eslint-disable-next-line jsx-a11y/no-noninteractive-tabindex -- it scrolls, so a keyboard must be able to reach it
        tabIndex={0}
        aria-label="Kinds of shops"
        className="mt-8 flex snap-x scroll-px-[max(1.25rem,calc(50vw-34.75rem))] [scrollbar-width:none] gap-4 overflow-x-auto px-[max(1.25rem,calc(50vw-34.75rem))] outline-none focus-visible:ring-[3px] focus-visible:ring-ring/60 focus-visible:ring-inset [&::-webkit-scrollbar]:hidden"
      >
        {SHOPS.map(([file, kind, offer, alt]) => (
          <li key={file} className="w-[74vw] max-w-[22rem] shrink-0 snap-start">
            <Image src={`/art/photos/shop-${file}.webp`} width={1000} height={1250} sizes="(min-width: 30rem) 22rem, 74vw" alt={alt} className="aspect-[4/5] w-full rounded-[1.5rem] object-cover" />
            <h3 className="mt-4 text-xl font-semibold tracking-tight">{kind}</h3>
            <p className="text-muted-foreground text-lg text-pretty">{offer}</p>
          </li>
        ))}
      </ul>
    </div>
  );
}
