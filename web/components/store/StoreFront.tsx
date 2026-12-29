"use client";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { AlertCircle, ArrowRight, ShoppingCart } from "@/components/icons";
import { Photo } from "@/components/products/Photo";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import type { StoreFront } from "@/graphql/store";
import { restMoney } from "@/lib/merchant/format";
import { fewLeft, sections, soldOut } from "@/lib/products/choices";
import type { Product } from "@/lib/products/types";
import { addMany, due, roomFor, shelf, underWay } from "@/lib/store/basket";
import { dateIn, dayName, inline, moment } from "@/lib/store/times";
import { useBasket, usePlaced } from "@/lib/store/useBasket";
import { count, quantityOf, reprice } from "@/lib/till/cart";
import { Basket } from "./Basket";
import { ProductSheet } from "./ProductSheet";
import { StoreHeader } from "./StoreHeader";

const REFRESH_MS = 60_000;

// Prices, stock and pickup times, read again now and then while someone is looking.
export function useFreshStore() {
  const router = useRouter();
  useEffect(() => {
    const look = () => document.visibilityState === "visible" && router.refresh();
    const timer = setInterval(look, REFRESH_MS);
    document.addEventListener("visibilitychange", look);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", look);
    };
  }, [router]);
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
  const money = (minor: number) => restMoney(minor, currency);
  const items = count(cart);
  const { total } = due(cart, tax);
  const orders = takesOrders(store) && !store.pausedUntil;
  const groups = sections(products);

  const checkout = (
    <Button asChild={orders} size="xl" className="h-14 w-full text-base" disabled={!orders}>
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

  return (
    <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <div className="min-w-0 space-y-8">
        <StoreHeader store={store} now={now} />
        {placed && (
          <Link href={`/o/${placed.code}`} className="surface pressable flex items-center gap-4 p-4">
            <span className="font-display tabular text-2xl">{placed.number}</span>
            <span className="min-w-0 flex-1 text-sm">
              <span className="block font-medium">Your last order</span>
              <span className="text-muted-foreground">See how far it is</span>
            </span>
            <ArrowRight className="size-5 shrink-0" aria-hidden />
          </Link>
        )}
        <p className="flex items-center gap-2 px-1 font-medium text-pretty" data-testid="pickup-text">
          {!orders && <AlertCircle className="size-4 shrink-0" aria-hidden />}
          {pickupText(store, now)}
        </p>
        {groups.length > 1 && (
          <nav aria-label="Headings" className="bg-background/85 sticky top-16 z-20 -mx-4 flex gap-2 overflow-x-auto px-4 py-2 backdrop-blur [scrollbar-width:none]">
            {groups.map(
              ({ name }, i) =>
                name && (
                  <a key={name} href={`#section-${i}`} className="hover:bg-accent bg-card shrink-0 rounded-full border px-4 py-2 text-sm font-medium">
                    {name}
                  </a>
                ),
            )}
          </nav>
        )}
        {groups.map(({ name, products: own }, i) => (
          <section key={name} id={`section-${i}`} aria-label={name || "For sale"} className="scroll-mt-32">
            {name && <h2 className="font-display mb-3 px-1 text-2xl">{name}</h2>}
            <ul className="grid gap-3 sm:grid-cols-2">
              {own.map((item, n) => (
                <li key={item.id} className="stagger-in" style={{ "--i": n } as React.CSSProperties}>
                  <ProductCard item={item} inBasket={quantityOf(cart, item.id)} price={money(item.price)} onOpen={() => setOpen(item)} />
                </li>
              ))}
            </ul>
          </section>
        ))}
      </div>

      <aside aria-label="Your basket" className="hidden lg:block">
        <div className="surface sticky top-24 space-y-4 p-6">
          <h2 className="font-display text-xl">Your basket</h2>
          {items ? (
            <>
              <div className="max-h-[50dvh] overflow-y-auto">{basket}</div>
              {checkout}
            </>
          ) : (
            <p className="text-muted-foreground py-6 text-center text-sm text-pretty">Tap something you like and it lands here.</p>
          )}
        </div>
      </aside>

      {items > 0 && (
        <div className="sticky bottom-0 z-30 -mx-4 px-4 pb-[max(1rem,env(safe-area-inset-bottom))] lg:hidden">
          <Button size="xl" className="h-14 w-full justify-between text-base shadow-2xl" onClick={() => setShowBasket(true)}>
            <span className="flex items-center gap-2">
              <ShoppingCart className="size-5" /> {items} {items === 1 ? "item" : "items"}
            </span>
            <span className="tabular">{money(total)}</span>
          </Button>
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
      <ProductSheet item={open} room={open ? roomFor(open, cart) : 0} money={money} onClose={() => setOpen(null)} onAdd={(item, choices, quantity) => setCart(addMany(cart, item, choices, quantity))} />
    </div>
  );
}

function ProductCard({ item, price, inBasket, onOpen }: { item: Product; price: string; inBasket: number; onOpen: () => void }) {
  const gone = soldOut(item);
  return (
    <button
      type="button"
      onClick={onOpen}
      className="surface pressable focus-visible:ring-ring/60 relative flex h-full min-h-32 w-full touch-manipulation overflow-hidden text-left outline-none focus-visible:ring-[3px]"
    >
      <span className="flex min-w-0 flex-1 flex-col gap-1 p-4">
        <span className="leading-snug font-medium text-balance break-words">{item.name}</span>
        {item.description && <span className="text-muted-foreground line-clamp-2 text-sm text-pretty">{item.description}</span>}
        <span className="mt-auto flex flex-wrap items-baseline gap-x-3 pt-2 text-sm">
          <span className="tabular font-medium">{price}</span>
          {(gone || fewLeft(item)) && <span className={gone ? "text-muted-foreground" : "font-medium"}>{gone ? "Sold out" : `${item.stock} left`}</span>}
        </span>
      </span>
      {item.photo && <Photo id={item.photo} className={gone ? "w-32 shrink-0 self-stretch opacity-50 grayscale" : "w-32 shrink-0 self-stretch"} />}
      {inBasket > 0 && (
        <span key={inBasket} className="bg-primary text-primary-foreground tabular pop-in absolute top-3 right-3 grid h-7 min-w-7 place-items-center rounded-full px-2 text-sm font-semibold ring-2 ring-white/70 dark:ring-black/50">
          {inBasket}
          <span className="sr-only"> in your basket</span>
        </span>
      )}
    </button>
  );
}
