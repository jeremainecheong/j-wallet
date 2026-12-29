"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { ArrowRight, Check, Loader2, MapPin, Repeat } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { CANCEL_STORE_ORDER_MUTATION, STORE_ORDER_QUERY, type CancelStoreOrderData, type CancelStoreOrderVariables, type StoreOrder, type StoreOrderData } from "@/graphql/store";
import { graphql, GraphQLRequestError } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { isZero } from "@/lib/rewards";
import { askAgainMs, headline, over, paid, STEPS, stepsDone } from "@/lib/store/progress";
import { notePlaced } from "@/lib/store/useBasket";
import { taxRows } from "@/lib/taxText";
import { chime, readySound } from "@/lib/till/chime";
import { cn } from "@/lib/utils";
import { mapLink } from "./StoreHeader";

// Asks how far the order is while someone is looking, and tells them when it is ready.
function useFollowed(initial: StoreOrder, start: string) {
  const [order, setOrder] = useState(initial);
  const [now, setNow] = useState(start);
  const last = useRef(initial.state);
  useEffect(() => {
    if (order.state === last.current) return;
    last.current = order.state;
    if (order.state !== "READY") return;
    chime();
    navigator.vibrate?.([120, 80, 120]);
  }, [order.state]);
  useEffect(() => notePlaced(order.code, { paid: paid(order), over: over(order) }), [order]);
  useEffect(() => {
    // Sound needs one touch of the page first.
    window.addEventListener("pointerdown", readySound, { once: true });
    return () => window.removeEventListener("pointerdown", readySound);
  }, []);
  const every = askAgainMs(order, now);
  useEffect(() => {
    if (every === null) return;
    let left = false;
    const ask = async () => {
      if (document.visibilityState !== "visible") return;
      const { storeOrder } = await graphql<StoreOrderData, { code: string }>(STORE_ORDER_QUERY, { code: initial.code }).catch(() => ({ storeOrder: null }));
      if (left) return;
      setNow(new Date().toISOString());
      if (storeOrder) setOrder(storeOrder);
    };
    const timer = setInterval(ask, every);
    document.addEventListener("visibilitychange", ask);
    return () => {
      left = true;
      clearInterval(timer);
      document.removeEventListener("visibilitychange", ask);
    };
  }, [every, initial.code]);
  return { order, setOrder, now };
}

export function FollowOrder({ initial, now: start }: { initial: StoreOrder; now: string }) {
  const { order, setOrder, now } = useFollowed(initial, start);
  const { state, number, customer, storeSlug, address, pickupNote, note, merchantName } = order;
  const { title, text } = headline(order, now);
  const done = stepsDone(order);
  const ready = state === "READY";
  return (
    <div className="space-y-4">
      {ready && <title>{`Ready: ${number}`}</title>}
      <section className={cn("bg-brand relative isolate overflow-hidden rounded-[2rem] p-6 text-center text-white", ready && "sheen")} aria-label="Your order">
        <p className="text-sm text-white/75">
          {merchantName} · {customer}
        </p>
        <p className="font-display tabular mt-3 text-[5.5rem] leading-none tracking-tight" data-testid="pickup-number">
          {number}
        </p>
        <div aria-live="polite" className="mt-4">
          <h1 className="font-display text-2xl text-balance" data-testid="order-state">
            {title}
          </h1>
          <p className="mt-1 text-pretty text-white/80">{text}</p>
        </div>
        {done > 0 && state !== "COLLECTED" && <Steps done={done} />}
        {(state === "UNPAID" || state === "PAYING") && (
          <Button asChild size="xl" className="mt-6 w-full bg-white text-black hover:bg-white/90">
            <Link href={`/checkout/${order.orderId}`}>
              {state === "UNPAID" ? `Pay ${formatMoney(order.total)}` : "See the payment"} <ArrowRight />
            </Link>
          </Button>
        )}
      </section>

      {!over(order) && (
        <a href={mapLink(address)} target="_blank" rel="noreferrer" className="surface pressable flex items-center gap-4 p-5">
          <MapPin className="size-6 shrink-0" aria-hidden />
          <span className="min-w-0 flex-1">
            <span className="block font-medium break-words">{address}</span>
            {pickupNote && <span className="text-muted-foreground block text-sm text-pretty">{pickupNote}</span>}
          </span>
          <ArrowRight className="size-5 shrink-0" aria-hidden />
        </a>
      )}

      <section className="surface p-5" aria-label="What you ordered">
        <ul className="divide-y">
          {order.lines.map((line, i) => (
            <li key={i} className="flex justify-between gap-4 py-2.5 first:pt-0">
              <span className="min-w-0">
                <span className="block break-words">
                  <span className="tabular">{line.quantity} × </span>
                  {line.name}
                </span>
                {line.detail && <span className="text-muted-foreground block text-sm break-words">{line.detail}</span>}
              </span>
              <span className="tabular shrink-0">{formatMoney({ ...line.price, amountMinor: String(BigInt(line.price.amountMinor) * BigInt(line.quantity)) })}</span>
            </li>
          ))}
        </ul>
        <dl className="space-y-1.5 border-t pt-3">
          {order.discount && <Row label={order.discount.code} value={`−${formatMoney(order.discount.amount)}`} />}
          {taxRows(order, order.taxAdded).map(([label, value]) => (
            <Row key={label} label={label} value={value} />
          ))}
          <div className="flex justify-between gap-4 text-lg font-semibold">
            <dt>Total</dt>
            <dd className="tabular">{formatMoney(order.total)}</dd>
          </div>
          {!isZero(order.refunded) && <Row label="Given back" value={formatMoney(order.refunded)} />}
        </dl>
        {note && <p className="bg-muted mt-4 rounded-xl p-3 text-sm break-words">{note}</p>}
      </section>

      <div className="grid gap-2">
        {storeSlug && (
          <Button asChild size="xl" variant={over(order) ? "default" : "outline"}>
            <Link href={`/s/${storeSlug}`}>
              <Repeat /> Order again
            </Link>
          </Button>
        )}
        {state === "NEW" && <CancelOrder order={order} onCancelled={setOrder} />}
      </div>
    </div>
  );
}

const Row = ({ label, value }: { label: string; value: string }) => (
  <div className="text-muted-foreground flex justify-between gap-4 text-sm">
    <dt className="break-words">{label}</dt>
    <dd className="tabular shrink-0">{value}</dd>
  </div>
);

function Steps({ done }: { done: number }) {
  return (
    <ol className="mt-7 grid grid-cols-3 gap-2">
      {STEPS.map((step, i) => {
        const here = i === done - 1;
        return (
          <li key={step} aria-current={here ? "step" : undefined} className="grid gap-2">
            <span aria-hidden className="h-1.5 overflow-hidden rounded-full bg-white/20">
              <span className={cn("ease-out-expo block h-full origin-left rounded-full bg-white transition-transform duration-700 motion-reduce:transition-none", i >= done && "scale-x-0")} />
            </span>
            <span className={cn("flex items-center justify-center gap-1 text-xs", here ? "font-semibold" : "text-white/70")}>
              {i < done && !here && <Check className="size-3" aria-hidden />}
              {step}
            </span>
          </li>
        );
      })}
    </ol>
  );
}

function CancelOrder({ order, onCancelled }: { order: StoreOrder; onCancelled: (order: StoreOrder) => void }) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const key = useRef<string | null>(null);
  async function cancel() {
    key.current ??= crypto.randomUUID();
    setBusy(true);
    setProblem(null);
    try {
      const { cancelStoreOrder } = await graphql<CancelStoreOrderData, CancelStoreOrderVariables>(CANCEL_STORE_ORDER_MUTATION, { input: { code: order.code, idempotencyKey: key.current } });
      if (cancelStoreOrder.storeOrder) {
        setOpen(false);
        onCancelled(cancelStoreOrder.storeOrder);
      } else setProblem(cancelStoreOrder.errors[0].message);
    } catch (error) {
      setProblem(error instanceof GraphQLRequestError ? error.message : "Something went wrong. Try again.");
    }
    setBusy(false);
  }
  return (
    <>
      <Button variant="ghost" className="text-muted-foreground" onClick={() => setOpen(true)}>
        Cancel this order
      </Button>
      <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Cancel order {order.number}?</DialogTitle>
            <DialogDescription>You get {formatMoney(order.total)} back the way you paid. A card can take a few days to show it.</DialogDescription>
          </DialogHeader>
          {problem && (
            <p role="alert" className="text-destructive text-sm">
              {problem}
            </p>
          )}
          <DialogFooter>
            <Button variant="outline" disabled={busy} onClick={() => setOpen(false)}>
              Keep it
            </Button>
            <Button variant="destructive" disabled={busy} onClick={() => void cancel()}>
              {busy && <Loader2 className="animate-spin" />} Cancel and refund
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
