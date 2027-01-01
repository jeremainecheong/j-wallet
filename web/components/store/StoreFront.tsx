"use client";

import Link from "next/link";
import { useEffect, useMemo, useRef, useState } from "react";
import { AlertCircle, ArrowRight } from "@/components/icons";
import { Photo } from "@/components/products/Photo";
import { useFreshen } from "@/components/shell/useFreshen";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import type { StoreFront } from "@/graphql/store";
import { restMoney } from "@/lib/merchant/format";
import { fly, type Flight } from "@/lib/motion/fly";
import { fewLeft, sections, soldOut } from "@/lib/products/choices";
import type { Product } from "@/lib/products/types";
import { addMany, due, roomFor, shelf, underWay } from "@/lib/store/basket";
import { dateIn, dayName, inline, moment } from "@/lib/store/times";
import { useBasket, usePlaced } from "@/lib/store/useBasket";
import { count, quantityOf, reprice } from "@/lib/till/cart";
import { cn } from "@/lib/utils";
import { Basket } from "./Basket";
import { ProductSheet } from "./ProductSheet";
import { StoreHeader } from "./StoreHeader";

const REFRESH_MS = 60_000;
// Up to this many products, headings would leave one or two alone in a row.
const WITHOUT_HEADINGS = 16;

// Prices, stock and pickup times, read again now and then while someone is looking.
export function useFreshStore() {
  const freshen = useFreshen();
  useEffect(() => {
    const look = () => document.visibilityState === "visible" && void freshen();
    const timer = setInterval(look, REFRESH_MS);
    document.addEventListener("visibilitychange", look);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", look);
    };
  }, [freshen]);
}

export const takesOrders = ({ days, soonest }: Pick<StoreFront, "days" | "soonest">) => soonest !== null || days.length > 0;

// When an order placed now could be had, in one line.
function pickupText(store: StoreFront, now: string): string {
  const { soonest, days, timeZone, pausedUntil } = store;
  if (pausedUntil) return "The shop is catching up and takes no new orders for the moment.";
  if (soonest) return `Order now, ready about ${inline(moment(soonest, timeZone, now))}.`;
  if (days.length) return `Order now, pick up ${inline(dayName(days[0].date, dateIn(now, timeZone)))} or later.`;
  return "The shop takes no orders for now. Have a look and come back.";
}

export function StoreFrontView({ store, now }: { store: StoreFront; now: string }) {
  useFreshStore();
  const { products, tax, currency } = useMemo(() => shelf(store), [store]);
  const { cart: saved, setCart } = useBasket(store.slug);
  const cart = reprice(saved, products);
  const placed = underWay(usePlaced(), store.slug, new Date(now).getTime());
  const [open, setOpen] = useState<Product | null>(null);
  const [showBasket, setShowBasket] = useState(false);
  // What was just added flies from its picture into the bag, which may only now appear.
  const bag = useRef<HTMLImageElement>(null);
  const flight = useRef<Flight | null>(null);
  // The heading that is picked, or everything.
  const [only, setOnly] = useState<string | null>(null);
  const money = (minor: number) => restMoney(minor, currency);
  const items = count(cart);
  const { total } = due(cart, tax);
  useEffect(() => {
    if (flight.current) fly(flight.current, bag.current);
    flight.current = null;
  }, [items]);
  const orders = takesOrders(store) && !store.pausedUntil;
  const groups = sections(products);

  const checkout = (
    <Button asChild={orders} size="xl" className="w-full" disabled={!orders}>
      {orders ? (
        <Link href={`/s/${store.slug}/checkout`}>
          Choose a pickup time <ArrowRight />
        </Link>
      ) : (
        "No orders right now"
      )}
    </Button>
  );
  const basket = <Basket cart={cart} products={products} tax={tax} money={money} onChange={setCart} />;

  const shown = groups.some(({ name }) => name === only) ? groups.filter(({ name }) => name === only) : products.length > WITHOUT_HEADINGS ? groups : [{ name: "", products: groups.flatMap((group) => group.products) }];
  const pill = (name: string | null, text: string) => (
    <button
      key={text}
      type="button"
      aria-pressed={only === name}
      onClick={() => setOnly(name)}
      className="border-border hover:bg-accent focus-visible:ring-ring/50 aria-pressed:bg-foreground aria-pressed:text-background aria-pressed:border-foreground h-11 shrink-0 rounded-full border px-5 font-medium transition-colors outline-none focus-visible:ring-[3px]"
    >
      {text}
    </button>
  );

  return (
    <div className="space-y-5 md:space-y-6">
      <StoreHeader store={store} now={now} />
      {placed && (
        <Link href={`/o/${placed.code}`} className="bg-vault pressable focus-visible:ring-ring/50 flex items-center gap-4 rounded-[1.25rem] px-5 py-4 outline-none focus-visible:ring-[3px]">
          <span className="font-display tabular text-3xl">{placed.number}</span>
          <span className="min-w-0 flex-1">
            <span className="block font-semibold">Your last order</span>
            <span className="text-vault-muted">See how far it is</span>
          </span>
          <ArrowRight className="size-5 shrink-0" aria-hidden />
        </Link>
      )}
      <div className="flex flex-wrap items-center justify-between gap-x-8 gap-y-4">
        {groups.length > 1 && (
          <div role="group" aria-label="What to show" className="-mx-4 flex gap-2 overflow-x-auto px-4 py-1 [scrollbar-width:none]">
            {pill(null, "Everything")}
            {groups.map(({ name }) => name && pill(name, name))}
          </div>
        )}
        <p className="flex items-center gap-2 text-pretty" data-testid="pickup-text">
          {!orders && <AlertCircle className="size-4 shrink-0" aria-hidden />}
          {pickupText(store, now)}
        </p>
      </div>
      {shown.map(({ name, products: own }) => (
        <section key={name} aria-label={name || "For sale"}>
          {name && name !== only && <h2 className="font-display mt-4 mb-4 text-3xl">{name}</h2>}
          <ul className="grid grid-cols-2 gap-x-3 gap-y-7 md:grid-cols-3 md:gap-x-5 md:gap-y-9 lg:grid-cols-4">
            {own.map((item, n) => (
              <li key={item.id} className="stagger-in" style={{ "--i": n } as React.CSSProperties}>
                <ProductCard item={item} eager={n < 4} inBasket={quantityOf(cart, item.id)} price={money(item.price)} onOpen={() => setOpen(item)} />
              </li>
            ))}
          </ul>
        </section>
      ))}

      {items > 0 && (
        <div className="pointer-events-none sticky bottom-0 z-30 flex justify-center pb-[max(1rem,env(safe-area-inset-bottom))]">
          <button
            type="button"
            onClick={() => setShowBasket(true)}
            className="pressable appear focus-visible:ring-ring/60 pointer-events-auto relative flex min-h-17 w-full max-w-3xl items-center gap-4 rounded-full bg-[#1f2e4a] py-2.5 pr-2.5 pl-22 text-left text-[#fff] sm:pl-27 shadow-[0_24px_48px_-18px_#1f2e4a8c] outline-none focus-visible:ring-[4px] big-text:pl-7"
          >
            {/* eslint-disable-next-line @next/next/no-img-element -- small, in its one size */}
            <img ref={bag} src="/art/objects/paper-bag.webp" width={495} height={708} alt="" draggable={false} className="big-text:hidden pointer-events-none absolute bottom-3 left-4.5 h-auto w-13 origin-bottom sm:left-7 sm:w-15 drop-shadow-[0_10px_8px_#0000004d]" />
            {/* On a phone there is room for how many, not for the word. */}
            <span aria-hidden className="big-text:hidden absolute top-0 left-14.5 flex h-6 min-w-6 items-center justify-center rounded-full bg-[#f7e8ae] px-1.5 text-sm font-semibold text-[#161a17] sm:hidden">
              {items}
            </span>
            <span className="min-w-0 flex-1 font-semibold max-sm:sr-only big-text:not-sr-only">
              {items} {items === 1 ? "item" : "items"}
              {store.soonest && orders && <span className="ml-4 font-normal text-[#c3cfe0] max-sm:hidden">Ready about {inline(moment(store.soonest, store.timeZone, now))}</span>}
            </span>
            <span className="flex min-h-12 items-center justify-between gap-2.5 rounded-full bg-[#fff] px-6 font-semibold text-[#161a17] max-sm:flex-1 big-text:flex-none">
              See your basket <span className="tabular">{money(total)}</span>
            </span>
          </button>
        </div>
      )}
      <Dialog open={showBasket && items > 0} onOpenChange={setShowBasket}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Your basket</DialogTitle>
            <DialogDescription>From {store.merchantName}</DialogDescription>
          </DialogHeader>
          {basket}
          {saved.length > cart.length && (
            <Alert>
              <AlertCircle />
              <AlertDescription>Something you had chosen is no longer sold, so it is gone from your basket.</AlertDescription>
            </Alert>
          )}
          {checkout}
        </DialogContent>
      </Dialog>
      <ProductSheet
        item={open}
        room={open ? roomFor(open, cart) : 0}
        money={money}
        onClose={() => setOpen(null)}
        onAdd={(item, choices, quantity, from) => {
          flight.current = from;
          setCart(addMany(cart, item, choices, quantity));
        }}
      />
    </div>
  );
}

function ProductCard({ item, price, inBasket, eager, onOpen }: { item: Product; price: string; inBasket: number; eager: boolean; onOpen: () => void }) {
  const gone = soldOut(item);
  return (
    <button type="button" onClick={onOpen} className="group relative block w-full touch-manipulation rounded-[1.25rem] text-left outline-none">
      <span className="group-focus-visible:ring-ring/60 bg-shelf block aspect-square overflow-hidden rounded-[1.25rem] group-focus-visible:ring-[4px]">
        {item.photo ? (
          <Photo id={item.photo} eager={eager} className={cn("ease-out-expo size-full bg-transparent transition-transform duration-500 group-hover:scale-[1.035] motion-reduce:transition-none", gone && "opacity-45")} />
        ) : (
          <span aria-hidden className={cn("font-display flex size-full items-end p-4 text-2xl leading-[0.95] break-words md:p-6 md:text-4xl", gone && "opacity-45")}>
            {item.name}
          </span>
        )}
      </span>
      <span className="mt-3 block text-[1.05rem] leading-snug font-semibold text-balance break-words">{item.name}</span>
      <span className="mt-0.5 flex flex-wrap items-baseline justify-between gap-x-3">
        <span className="tabular text-muted-foreground">{price}</span>
        {(gone || fewLeft(item)) && <span className="text-sm">{gone ? "Sold out" : `${item.stock} left`}</span>}
      </span>
      {inBasket > 0 && (
        <span key={inBasket} className="bg-primary text-primary-foreground tabular pop-in absolute top-3 right-3 grid h-8 min-w-8 place-items-center rounded-full px-2 font-semibold">
          {inBasket}
          <span className="sr-only"> in your basket</span>
        </span>
      )}
    </button>
  );
}
