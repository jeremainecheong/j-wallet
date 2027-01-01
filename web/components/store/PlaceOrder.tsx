"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useId, useMemo, useRef, useState, useSyncExternalStore } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ShopMark } from "@/components/brand/ShopMark";
import { AlertCircle, ArrowLeft, Loader2 } from "@/components/icons";
import { BackLink } from "@/components/shell/BackTo";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { PLACE_STORE_ORDER_MUTATION, type PlaceStoreOrderData, type PlaceStoreOrderInput, type PlaceStoreOrderVariables, type StoreFront } from "@/graphql/store";
import { signedInMark, rememberedEmail } from "@/lib/buyerSession";
import { graphql, GraphQLRequestError } from "@/lib/graphql";
import { restMoney } from "@/lib/merchant/format";
import { due, orderLines, shelf } from "@/lib/store/basket";
import { clock, dateIn, dayName, inline, moment } from "@/lib/store/times";
import { rememberPlaced, useBasket, usePlaced } from "@/lib/store/useBasket";
import { MIN_TOTAL, reprice } from "@/lib/till/cart";
import { store as keep, stored } from "@/lib/till/store";
import { cn } from "@/lib/utils";
import { Basket } from "./Basket";
import { takesOrders, useFreshStore } from "./StoreFront";

const NAME = "jwallet.pickupName";
const never = () => () => {};
// After these the page shows something else than the shop would sell, so it reads the store again.
const LOOK_AGAIN = new Set(["PRICE_CHANGED", "SOLD_OUT", "TIME_GONE", "NOT_PAYABLE"]);

export function PlaceOrder({ store, now }: { store: StoreFront; now: string }) {
  useFreshStore();
  const router = useRouter();
  const id = useId();
  const { products, tax, currency } = useMemo(() => shelf(store), [store]);
  const { cart: saved, ready } = useBasket(store.slug);
  const cart = reprice(saved, products);
  const signedIn = useSyncExternalStore(never, () => signedInMark() !== null, () => false);
  const remembered = useSyncExternalStore(never, () => stored(NAME) ?? "", () => "");
  const knownEmail = useSyncExternalStore(never, rememberedEmail, () => "");
  const [name, setName] = useState<string | null>(null);
  const [email, setEmail] = useState<string | null>(null);
  const [note, setNote] = useState("");
  // Null for as soon as possible.
  const [chosen, setChosen] = useState<string | null>(null);
  const [day, setDay] = useState<string | null>(null);
  const [later, setLater] = useState(false);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  // The same request keeps its key, so pressing again after a lost answer never orders twice.
  const sent = useRef<{ body: string; key: string } | null>(null);

  // The page is kept when someone moves on to pay or looks at the shelves again. Coming back finds it as it was, ready to press
  // again. Once that order is paid, the next one has a time and a note of its own.
  useEffect(() => () => setBusy(false), []);
  const paid = usePlaced().filter((one) => one.paid && one.slug === store.slug).map(({ code }) => code).join();
  const [ended, setEnded] = useState(paid);
  if (paid !== ended) {
    setEnded(paid);
    setLater(false);
    setDay(null);
    setChosen(null);
    setNote("");
  }

  const money = (minor: number) => restMoney(minor, currency);
  const { total } = due(cart, tax);
  const today = dateIn(now, store.timeZone);
  const wantsTime = later || !store.soonest;
  const picked = store.days.find(({ date }) => date === day) ?? store.days[0];
  const time = wantsTime ? (picked?.times.find((one) => one === chosen) ?? picked?.times[0] ?? null) : null;
  const orders = takesOrders(store) && !store.pausedUntil;

  if (ready && cart.length === 0 && !busy) {
    return (
      <div className="mx-auto flex max-w-md flex-col items-center gap-3 py-10 text-center">
        <ArtIcon name="bag" className="mb-3" />
        <h1 className="font-display text-3xl">Your basket is empty</h1>
        <p className="text-muted-foreground mb-4 text-pretty">Choose something first, then come back here.</p>
        <Button asChild>
          <Link href={`/s/${store.slug}`}>See what {store.merchantName} sells</Link>
        </Button>
      </div>
    );
  }

  async function place(event: React.FormEvent) {
    event.preventDefault();
    const customer = (name ?? remembered).trim();
    const input: PlaceStoreOrderInput = {
      slug: store.slug,
      lines: orderLines(cart),
      totalMinor: String(total),
      pickupAt: time,
      customer,
      note: note.trim(),
      email: signedIn ? "" : (email ?? knownEmail).trim(),
    };
    const body = JSON.stringify(input);
    if (sent.current?.body !== body) sent.current = { body, key: crypto.randomUUID() };
    setBusy(true);
    setProblem(null);
    try {
      const { placeStoreOrder } = await graphql<PlaceStoreOrderData, PlaceStoreOrderVariables>(PLACE_STORE_ORDER_MUTATION, { input: { ...input, idempotencyKey: sent.current.key } });
      const { storeOrder, errors } = placeStoreOrder;
      if (storeOrder) {
        keep(NAME, customer);
        rememberPlaced({ code: storeOrder.code, slug: store.slug, number: storeOrder.number, at: Date.now() });
        router.push(`/checkout/${storeOrder.orderId}`);
        return;
      }
      const [error] = errors;
      if (error.code !== "RETRY") sent.current = null;
      if (LOOK_AGAIN.has(error.code)) router.refresh();
      setProblem(error.message);
    } catch (error) {
      setProblem(error instanceof GraphQLRequestError ? error.message : "Something went wrong. Try again; you will not order twice.");
    }
    setBusy(false);
  }

  return (
    <form onSubmit={place} className="@container" aria-labelledby={`${id}-title`}>
      <div className="grid items-start gap-x-16 gap-y-8 @3xl:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)] @3xl:grid-rows-[auto_1fr]">
        <div className="min-w-0 space-y-8 @3xl:col-start-2">
          <div>
            <BackLink href={`/s/${store.slug}`} className="text-muted-foreground hover:text-foreground inline-flex min-h-10 items-center gap-1.5 font-medium @3xl:hidden">
              <ArrowLeft className="size-4" aria-hidden /> {store.merchantName}
            </BackLink>
            <h1 id={`${id}-title`} className="font-display text-[2rem] leading-[1.02]">
              When do you want it?
            </h1>
          </div>

          <section className="space-y-4" aria-label="Pickup time">
            {!orders ? (
              <p className="text-pretty">{store.pausedUntil ? "The shop is busy and takes no new orders right now. Your basket stays here." : "There are no free pickup times. Your basket stays here."}</p>
            ) : (
              <>
                {store.soonest && store.days.length > 0 && (
                  <div role="radiogroup" aria-label="When" className="big-text:grid-cols-1 grid grid-cols-2 gap-3">
                    <Choice name={`${id}-when`} on={!later} onChoose={() => setLater(false)} title="As soon as possible" hint={`About ${inline(moment(store.soonest, store.timeZone, now))}`} />
                    <Choice name={`${id}-when`} on={later} onChoose={() => setLater(true)} title="Later" hint="Choose a time" />
                  </div>
                )}
                {wantsTime && picked && (
                  <div className="grid gap-3">
                    {store.days.length > 1 && (
                      <div role="radiogroup" aria-label="Day" className="-mx-4 flex gap-2 overflow-x-auto px-4 py-1 [scrollbar-width:none] @3xl:mx-0 @3xl:flex-wrap @3xl:px-0">
                        {store.days.map(({ date }) => (
                          <label
                            key={date}
                            className={cn(
                              "has-focus-visible:ring-ring/60 flex min-h-11 shrink-0 cursor-pointer items-center rounded-full border px-5 font-medium has-focus-visible:ring-[3px]",
                              date === picked.date ? "bg-foreground text-background border-foreground" : "hover:bg-accent",
                            )}
                          >
                            <input type="radio" name={`${id}-day`} className="sr-only" checked={date === picked.date} onChange={() => setDay(date)} />
                            {dayName(date, today)}
                          </label>
                        ))}
                      </div>
                    )}
                    <div className="grid gap-2">
                      <Label htmlFor={`${id}-time`}>Time</Label>
                      <select id={`${id}-time`} value={time ?? ""} onChange={(event) => setChosen(event.target.value)} className="select-chevron border-input bg-background focus-visible:border-ring focus-visible:ring-ring/50 tabular h-12 w-full appearance-none rounded-[0.875rem] border px-3.5 text-base outline-none focus-visible:ring-[3px]">
                        {picked.times.map((one) => (
                          <option key={one} value={one}>
                            {clock(one, store.timeZone)}
                          </option>
                        ))}
                      </select>
                    </div>
                  </div>
                )}
              </>
            )}
            <p className="text-muted-foreground text-pretty">
              Pick up at {store.address}.{store.pickupNote && ` ${store.pickupNote}`}
            </p>
          </section>

          <section className="grid gap-5" aria-label="About you">
            <div className="grid gap-2">
              <Label htmlFor={`${id}-name`}>Name to call</Label>
              <Input id={`${id}-name`} value={name ?? remembered} onChange={(event) => setName(event.target.value)} maxLength={40} autoComplete="given-name" className="h-12" required />
            </div>
            {!signedIn && (
              <div className="grid gap-2">
                <Label htmlFor={`${id}-email`}>Email (optional)</Label>
                <Input id={`${id}-email`} type="email" value={email ?? knownEmail} onChange={(event) => setEmail(event.target.value)} maxLength={254} autoComplete="email" inputMode="email" className="h-12" aria-describedby={`${id}-email-hint`} />
                <p id={`${id}-email-hint`} className="text-muted-foreground text-sm">
                  We write once, when it is ready.
                </p>
              </div>
            )}
            <div className="grid gap-2">
              <Label htmlFor={`${id}-note`}>Note for the shop (optional)</Label>
              <Textarea id={`${id}-note`} value={note} onChange={(event) => setNote(event.target.value)} maxLength={200} rows={2} className="text-base" />
            </div>
          </section>
        </div>

        <section className="bg-vault min-w-0 rounded-[1.75rem] p-5 @md:p-7 @3xl:col-start-1 @3xl:row-span-2 @3xl:row-start-1 @3xl:p-9" aria-label="Your order">
          <div className="mb-4 flex items-center gap-3.5">
            <ShopMark name={store.merchantName} className="size-13 text-2xl" />
            <p className="min-w-0 flex-1">
              <span className="block truncate text-[1.05rem] font-semibold">{store.merchantName}</span>
              <Link href={`/s/${store.slug}`} className="text-vault-muted underline underline-offset-4">
                Change your basket
              </Link>
            </p>
          </div>
          <Basket cart={cart} products={products} tax={tax} money={money} />
        </section>

        <div className="min-w-0 space-y-4 @3xl:col-start-2">
          {total > 0 && total < MIN_TOTAL && <p className="text-muted-foreground text-center">Orders start at {money(MIN_TOTAL)}.</p>}
          {problem && (
            <Alert variant="destructive" role="alert">
              <AlertCircle />
              <AlertDescription>{problem}</AlertDescription>
            </Alert>
          )}
          <Button type="submit" size="xl" className="w-full" disabled={busy || !ready || !orders || total < MIN_TOTAL} aria-busy={busy}>
            {busy && <Loader2 className="animate-spin" />}
            Continue to pay <span className="tabular">{money(total)}</span>
          </Button>
          <p className="text-muted-foreground text-center text-sm text-pretty">Your time is held for 15 minutes while you pay.</p>
        </div>
      </div>
    </form>
  );
}

function Choice({ name, on, onChoose, title, hint }: { name: string; on: boolean; onChoose: () => void; title: string; hint: string }) {
  return (
    <label className={cn("has-focus-visible:ring-ring/60 flex min-h-18 cursor-pointer flex-col justify-center rounded-[0.875rem] border px-4 py-3 has-focus-visible:ring-[3px]", on ? "border-primary bg-vault shadow-[inset_0_0_0_1px_var(--primary)]" : "border-input hover:bg-muted")}>
      <input type="radio" name={name} className="sr-only" checked={on} onChange={onChoose} />
      <span className="leading-tight font-semibold">{title}</span>
      <span className="text-muted-foreground tabular mt-0.5 text-sm">{hint}</span>
    </label>
  );
}
