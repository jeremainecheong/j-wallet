"use client";

import Image from "next/image";
import { useEffect, useRef } from "react";
import { ShopMark } from "@/components/brand/ShopMark";
import { ArrowLeft, ArrowRight } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { calm } from "@/lib/motion/calm";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";

// Examples of what a shop can offer, each of them something the app does. The photographs are made up, like the shops.
// stamps: how many of how many its card shows; without them, an amount to spend.
const SHOPS: readonly { file: string; name: string; kind: string; offer: string; alt: string; stamps?: [number, number]; has?: string }[] = [
  { file: "homegoods", name: "Fern & Field", kind: "Home goods", offer: "Every 8th visit is free", stamps: [6, 8], alt: "Someone in an apron waters a fern on the shelves of a home goods shop." },
  { file: "barber", name: "Ash & Comb Barbers", kind: "Barber", offer: "Every 6th cut is free", stamps: [3, 6], alt: "A barber cuts a customer's hair." },
  { file: "books", name: "Northside Books", kind: "Books", offer: "5% back to spend next time", has: "$4.10", alt: "A bookseller on a ladder puts a book on a high shelf." },
  { file: "ceramics", name: "Plum Harbor Ceramics", kind: "Pottery studio", offer: "Ten classes for the price of nine", stamps: [7, 10], alt: "A potter shapes a bowl on the wheel." },
  { file: "bakery", name: "Marrow Street Bakery", kind: "Bakery", offer: "$8 off after ten visits", stamps: [9, 10], alt: "A baker slides fresh loaves onto a rack." },
  { file: "cycles", name: "Kestrel Cycles", kind: "Bicycles", offer: "$25 off after five services", stamps: [2, 5], alt: "A mechanic trues a bicycle wheel." },
  { file: "florist", name: "Juniper & Rust Plants", kind: "Flowers", offer: "A bouquet every week, paid monthly", has: "Friday", alt: "A florist ties a bouquet." },
  { file: "records", name: "Velvet Anchor Records", kind: "Records", offer: "5% back on every record", has: "$6.25", alt: "Someone files a record on a shelf." },
  { file: "tea", name: "Pearl & Pine Tea", kind: "Tea", offer: "Every 8th pouch is free", stamps: [5, 8], alt: "A tea seller weighs leaves at the counter." },
  { file: "candles", name: "Tallow & Wick Candles", kind: "Candles", offer: "Pay $50, get $55 to spend", has: "$55.00", alt: "A candle maker pours wax into jars." },
];

// One row of photographs that runs off the page on both sides, each with the shop's own card tucked behind its lower edge. The
// card comes out when the pointer is on it, or when the photograph is in the middle of a phone. It scrolls by hand, by key,
// by dragging, or with the two arrows.
export function ShopRow() {
  const row = useRef<HTMLUListElement>(null);
  const move = (by: number) => {
    const card = row.current?.querySelector("li");
    if (card) row.current?.scrollBy({ left: by * (card.clientWidth + 16), behavior: calm() ? "auto" : "smooth" });
  };

  // Take hold of the row with a mouse and pull; let go and it runs on a little.
  useEffect(() => {
    const here = row.current;
    if (!here) return;
    let from: { x: number; left: number } | null = null;
    let speed = 0;
    let last = 0;
    const down = (event: PointerEvent) => {
      if (event.pointerType !== "mouse" || event.button) return;
      from = { x: event.clientX, left: here.scrollLeft };
      last = event.clientX;
      speed = 0;
      here.style.scrollSnapType = "none";
      here.dataset.held = "";
    };
    const pull = (event: PointerEvent) => {
      if (!from) return;
      here.scrollLeft = from.left + from.x - event.clientX;
      speed = speed * 0.6 + (last - event.clientX) * 0.4;
      last = event.clientX;
    };
    const release = () => {
      if (!from) return;
      from = null;
      delete here.dataset.held;
      const card = (here.querySelector("li")?.clientWidth ?? 1) + 16;
      here.scrollTo({ left: Math.round((here.scrollLeft + speed * 14) / card) * card, behavior: calm() ? "auto" : "smooth" });
      setTimeout(() => here.style.removeProperty("scroll-snap-type"), 600);
    };
    here.addEventListener("pointerdown", down);
    addEventListener("pointermove", pull, { passive: true });
    addEventListener("pointerup", release);
    addEventListener("pointercancel", release);
    return () => {
      here.removeEventListener("pointerdown", down);
      removeEventListener("pointermove", pull);
      removeEventListener("pointerup", release);
      removeEventListener("pointercancel", release);
    };
  }, []);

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
        // It scrolls, so a keyboard must be able to reach it.
        tabIndex={0}
        aria-label="Kinds of shops"
        className="cursor-grab data-held:cursor-grabbing mt-8 flex snap-x scroll-px-[max(1.25rem,calc(50vw-34.75rem))] [scrollbar-width:none] gap-4 overflow-x-auto px-[max(1.25rem,calc(50vw-34.75rem))] outline-none select-none focus-visible:ring-[3px] focus-visible:ring-ring/60 focus-visible:ring-inset [&::-webkit-scrollbar]:hidden"
      >
        {SHOPS.map(({ file, kind, offer, alt, ...card }) => (
          <li key={file} className="shop-photo group w-[74vw] max-w-[22rem] shrink-0 snap-start">
            <div className="relative aspect-[4/5] overflow-clip rounded-[1.5rem]">
              <Image
                src={`/art/photos/shop-${file}.webp`}
                width={1000}
                height={1250}
                sizes="(min-width: 30rem) 22rem, 74vw"
                alt={alt}
                draggable={false}
                className="size-full object-cover transition-transform duration-[900ms] ease-out-expo group-hover:scale-[1.04] motion-reduce:transition-none motion-reduce:group-hover:scale-none"
              />
              <ShopCard {...card} />
            </div>
            <h3 className="mt-4 text-xl font-semibold tracking-tight">{kind}</h3>
            <p className="text-muted-foreground text-lg text-pretty">{offer}</p>
          </li>
        ))}
      </ul>
    </div>
  );
}

// Decoration: what it says stands under the photograph in words.
function ShopCard({ name, stamps, has }: { name: string; stamps?: [number, number]; has?: string }) {
  const { card, ink } = shopLook(name);
  return (
    <div aria-hidden className="shop-photo-card absolute inset-x-4 bottom-4 rounded-2xl p-3.5 shadow-[0_18px_36px_-14px_#161a17b3,inset_0_1px_#ffffff73]" style={{ background: card, color: ink }}>
      <p className="flex items-center gap-2.5 font-semibold tracking-tight">
        <ShopMark name={name} className="size-8 text-lg" />
        <span className="min-w-0 flex-1 truncate">{name}</span>
        {has && <span className="font-figure text-lg">{has}</span>}
      </p>
      {stamps && (
        <span className="mt-3 flex gap-1.5">
          {Array.from({ length: stamps[1] }, (_, i) => (
            <span key={i} className={cn("h-3.5 flex-1 rounded-[4px]", i < stamps[0] ? "bg-current" : "opacity-45 ring-[1.5px] ring-current ring-inset")} />
          ))}
        </span>
      )}
    </div>
  );
}
