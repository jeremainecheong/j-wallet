"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { ArtIcon } from "@/components/art-icons";
import { AlertCircle, Loader2, Minus, Plus, Trash } from "@/components/icons";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { PaperSlot } from "@/components/buyer/ReceiptLines";
import { Rolling } from "@/components/motion/RollingMoney";
import { Photo } from "@/components/products/Photo";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { restMoney } from "@/lib/merchant/format";
import { TillError, tillFetch } from "@/lib/till/browser";
import type { TaxSettings } from "@/lib/tax";
import { addAmount, addItem, changeQuantity, count, priced, quantityOf, MIN_TOTAL, reprice, saleRequest, type Cart } from "@/lib/till/cart";
import { readySound } from "@/lib/till/chime";
import { useOnline, useSaved } from "@/lib/till/store";
import { useItems } from "@/lib/till/useItems";
import { fewLeft, soldOut } from "@/lib/products/choices";
import type { Product } from "@/lib/products/types";
import type { Sale } from "@/lib/till/types";
import { cn } from "@/lib/utils";
import { AmountPad } from "./AmountPad";
import { ChooseDialog } from "./ChooseDialog";
import { SaleScreen } from "./SaleScreen";

const TRIES = 4;
const pause = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// Asks for the sale until the till knows whether it exists. The key is the same each time, so there is only ever one.
async function openSale(shop: string, cart: Cart, tax: TaxSettings): Promise<Sale> {
  const key = crypto.randomUUID();
  for (let attempt = 1; ; attempt++) {
    try {
      return await tillFetch<Sale>(shop, "/sales", { method: "POST", body: saleRequest(cart, tax), key });
    } catch (error) {
      if (!(error instanceof TillError) || !error.unreachable || attempt === TRIES) throw error;
      await pause(attempt * 400);
    }
  }
}

export function Register({
  shop,
  name,
  currency,
  items: sold,
  tax,
  test,
  mayEdit,
}: {
  shop: string;
  name: string;
  currency: string;
  items: Product[];
  tax: TaxSettings;
  test: boolean;
  mayEdit: boolean;
}) {
  const router = useRouter();
  const online = useOnline();
  const [saved, save] = useSaved(shop);
  const [items, refreshItems] = useItems(shop, sold);
  const cart = reprice(saved.cart, items);
  // Digits typed on the amount pad and not added yet. Charging takes them along.
  const [typed, setTyped] = useState(0);
  const [note, setNote] = useState("");
  const [charging, setCharging] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [showCart, setShowCart] = useState(false);
  const [choosing, setChoosing] = useState<Product | null>(null);

  const money = (minor: number) => restMoney(minor, currency);
  const setCart = (next: Cart) => {
    setProblem(null);
    save(() => ({ cart: next }));
  };
  const withTyped = (key: string) => addAmount(cart, typed, note, key);
  const addTyped = () => {
    setCart(withTyped(crypto.randomUUID()));
    setTyped(0);
    setNote("");
  };

  const tap = (item: Product) => (item.options.length > 0 ? setChoosing(item) : setCart(addItem(cart, item)));

  const charge = async () => {
    readySound();
    const ringing = withTyped(crypto.randomUUID());
    setCart(ringing);
    setTyped(0);
    setNote("");
    setCharging(true);
    try {
      const sale = await openSale(shop, ringing, tax);
      setShowCart(false);
      save(() => ({ sale }));
      refreshItems();
    } catch (error) {
      const { code, message, unreachable } = error instanceof TillError ? error : new TillError("Something went wrong.", "unknown");
      if (code === "session_missing" || code === "unauthorized") router.push("/sign-in?next=/till");
      if (code === "till_price_changed" || code === "till_item_gone") {
        refreshItems();
        setProblem("The shop's items just changed. Check the new total, then charge again.");
      } else if (code === "till_sold_out") {
        refreshItems();
        setProblem(message);
      } else {
        setProblem(unreachable ? "No connection, so nobody was charged. Your items are still here. Try again in a moment." : message);
      }
    } finally {
      setCharging(false);
    }
  };

  if (saved.sale) {
    return (
      <SaleScreen
        key={saved.sale.id}
        shop={shop}
        name={name}
        sale={saved.sale}
        test={test}
        onSale={(sale) => {
          save((now) => (now.sale?.id === sale.id ? { sale } : {}));
          // What was just sold is off the shelf before the next customer steps up.
          if (sale.status === "paid") refreshItems();
        }}
        onBack={() => save(() => ({ sale: null }))}
        onNext={() => {
          save(() => ({ sale: null, cart: [] }));
          refreshItems();
        }}
      />
    );
  }

  const { total: due, taxes } = priced(withTyped("typed"), tax);
  const added = tax.inclusive ? [] : taxes.filter(({ amount }) => amount > 0);
  const chargeButton = (
    <Button size="xl" className="h-14 w-full text-lg" disabled={due < MIN_TOTAL || charging} aria-busy={charging} onClick={charge}>
      {charging && <Loader2 className="animate-spin" />}
      {due > 0 ? `Charge ${money(due)}` : "Charge"}
    </Button>
  );
  const notices = (
    <>
      {added.length > 0 && (
        <ul className="text-muted-foreground space-y-1 text-sm" data-testid="tax-added">
          {added.map(({ name: label, percent_ppm, amount }) => (
            <li key={`${label} ${percent_ppm}`} className="flex justify-between gap-4">
              <span>{label}</span>
              <span className="tabular">{money(amount)}</span>
            </li>
          ))}
        </ul>
      )}
      {!online && !problem && (
        <Alert>
          <AlertCircle />
          <AlertDescription>No connection. You can keep adding items, and charge once it is back.</AlertDescription>
        </Alert>
      )}
      {due > 0 && due < MIN_TOTAL && <p className="text-muted-foreground text-center text-sm">Sales start at {money(MIN_TOTAL)}.</p>}
      {problem && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertDescription>{problem}</AlertDescription>
        </Alert>
      )}
    </>
  );
  const lines = <Lines cart={cart} money={money} onChange={(key, by) => setCart(changeQuantity(cart, key, by))} />;

  return (
    <div className="flex flex-1 max-lg:flex-col">
      <h1 className="sr-only">Sell</h1>
      <Tabs defaultValue={items.length ? "items" : "amount"} className="min-w-0 flex-1 gap-4 p-4 md:p-5">
        <TabsList className="h-11 w-full sm:w-72">
          <TabsTrigger value="items">Items</TabsTrigger>
          <TabsTrigger value="amount">Amount</TabsTrigger>
        </TabsList>
        <TabsContent value="items">
          {items.length ? (
            <ul className="big-text:grid-cols-1 grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-[repeat(auto-fill,minmax(10.5rem,1fr))]">
              {items.map((item, i) => (
                <li key={item.id} className="stagger-in" style={{ "--i": i } as React.CSSProperties}>
                  <ItemTile item={item} quantity={quantityOf(cart, item.id)} price={money(item.price)} onAdd={() => tap(item)} />
                </li>
              ))}
            </ul>
          ) : (
            <NoItems mayEdit={mayEdit} />
          )}
        </TabsContent>
        <TabsContent value="amount">
          <AmountPad value={typed} onValue={setTyped} note={note} onNote={setNote} onAdd={addTyped} text={money(typed)} />
        </TabsContent>
      </Tabs>

      <ChooseDialog item={choosing} money={money} onClose={() => setChoosing(null)} onAdd={(item, choices) => setCart(addItem(cart, item, choices))} />

      <aside aria-label="This sale" className="hidden w-[23rem] shrink-0 flex-col border-l lg:sticky lg:top-0 lg:flex lg:h-[calc(100dvh-3.75rem-var(--dock))]">
        <div className="flex h-18 items-center justify-between px-6">
          <h2 className="font-display text-2xl">This sale</h2>
          {cart.length > 0 && <ClearButton onClear={() => setCart([])} />}
        </div>
        {/* The sale is printed as it is rung up. */}
        <div className="min-h-0 flex-1 overflow-y-auto px-5">
          <PaperSlot className="sticky top-0" />
          {cart.length > 0 ? (
            <div className="-mt-2 px-2.5 pb-6 drop-shadow-[0_10px_12px_#161a1724]">
              <div className="receipt-edge receipt-paper px-4 pt-5 pb-6">{lines}</div>
            </div>
          ) : (
            lines
          )}
        </div>
        <div className="space-y-3 p-6">
          {notices}
          {due > 0 && (
            <p className="flex items-baseline justify-between gap-4 font-semibold tracking-tight">
              <span className="text-xl">Total</span>
              <span className="text-3xl">
                <span className="sr-only">{money(due)}</span>
                <Rolling text={money(due)} />
              </span>
            </p>
          )}
          {chargeButton}
        </div>
      </aside>

      <div className="bg-card/95 sticky bottom-0 z-10 space-y-3 border-t p-4 pb-[max(1rem,env(safe-area-inset-bottom))] backdrop-blur lg:hidden">
        {notices}
        <div className="big-text:flex-col flex gap-3">
          <Button variant="outline" size="xl" className="h-14" disabled={cart.length === 0} onClick={() => setShowCart(true)}>
            {count(cart)} {count(cart) === 1 ? "item" : "items"}
          </Button>
          <div className="flex-1">{chargeButton}</div>
        </div>
      </div>
      <Dialog open={showCart && cart.length > 0} onOpenChange={setShowCart}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>This sale</DialogTitle>
            <DialogDescription className="tabular">{money(due)} in total</DialogDescription>
          </DialogHeader>
          {lines}
          {chargeButton}
          <ClearButton
            onClear={() => {
              setShowCart(false);
              setCart([]);
            }}
          />
        </DialogContent>
      </Dialog>
    </div>
  );
}

const ClearButton = ({ onClear }: { onClear: () => void }) => (
  <Button variant="ghost" size="sm" className="text-muted-foreground" onClick={onClear}>
    <Trash /> Clear
  </Button>
);

// Its picture when it has one, so a hand finds it before the eye has read the name. The pictures stand on --shelf.
function ItemTile({ item, quantity, price, onAdd }: { item: Product; quantity: number; price: string; onAdd: () => void }) {
  const gone = soldOut(item);
  return (
    <button
      type="button"
      onClick={onAdd}
      disabled={gone}
      className={cn(
        "pressable bg-shelf focus-visible:ring-ring/60 relative flex h-full min-h-28 w-full touch-manipulation flex-col justify-between overflow-hidden rounded-[1.25rem] text-left outline-none select-none focus-visible:ring-[3px]",
        quantity > 0 && "ring-primary ring-2",
      )}
    >
      {item.photo ? (
        <Photo id={item.photo} eager className={cn("aspect-[5/4] w-full bg-transparent", gone && "opacity-40")} />
      ) : (
        <span aria-hidden className="h-3" />
      )}
      <span className="flex w-full flex-col gap-0.5 px-3.5 pt-1 pb-3">
        <span className={cn("leading-snug font-semibold tracking-tight text-balance break-words", !item.photo && "pr-9 text-lg")}>{item.name}</span>
        <span className="tabular text-muted-foreground flex w-full justify-between gap-2 text-sm">
          {price}
          {(gone || fewLeft(item)) && <span className="text-foreground font-semibold">{gone ? "Sold out" : `${item.stock} left`}</span>}
        </span>
      </span>
      {quantity > 0 && (
        <span
          key={quantity}
          className="bg-primary text-primary-foreground tabular animate-in zoom-in-75 absolute top-2.5 right-2.5 grid h-7 min-w-7 place-items-center rounded-full px-2 text-sm font-semibold duration-200 motion-reduce:animate-none"
        >
          {quantity}
          <span className="sr-only"> in this sale</span>
        </span>
      )}
    </button>
  );
}

const named = ({ name, detail }: Cart[number]) => (detail ? `${name}, ${detail},` : name);

function Lines({ cart, money, onChange }: { cart: Cart; money: (minor: number) => string; onChange: (key: string, by: number) => void }) {
  if (cart.length === 0) return <p className="text-muted-foreground py-10 text-center text-sm text-pretty">Tap an item, or type an amount.</p>;
  return (
    <ul className="divide-y">
      {cart.map((line) => (
        <li key={line.key} className="printed-line flex items-center gap-3 py-3">
          <div className="min-w-0 flex-1">
            <p className="font-medium break-words">{line.name}</p>
            {line.detail && <p className="text-muted-foreground text-sm break-words">{line.detail}</p>}
            <p className="tabular text-muted-foreground text-sm">{money(line.price * line.quantity)}</p>
          </div>
          <div className="flex shrink-0 items-center gap-1">
            <Button variant="outline" size="icon" className="size-10" aria-label={`One ${named(line)} less`} onClick={() => onChange(line.key, -1)}>
              {line.quantity === 1 ? <Trash /> : <Minus />}
            </Button>
            <span key={line.quantity} className="tabular animate-in zoom-in-75 w-8 text-center font-semibold duration-200 motion-reduce:animate-none">
              {line.quantity}
            </span>
            <Button variant="outline" size="icon" className="size-10" aria-label={`One ${named(line)} more`} onClick={() => onChange(line.key, 1)}>
              <Plus />
            </Button>
          </div>
        </li>
      ))}
    </ul>
  );
}

function NoItems({ mayEdit }: { mayEdit: boolean }) {
  return (
    <div className="flex flex-col items-center px-6 py-14 text-center">
      <ArtIcon name="bag" className="mb-4" />
      <h2 className="font-display text-2xl">Put your items here</h2>
      <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
        {mayEdit ? "Add what you sell most and ring it up with a tap. Until then, type an amount." : "A manager can add what you sell. Until then, type an amount."}
      </p>
      {mayEdit && (
        <Button asChild className="mt-5">
          <Link href="/till/items">
            <Plus /> Add items
          </Link>
        </Button>
      )}
    </div>
  );
}
