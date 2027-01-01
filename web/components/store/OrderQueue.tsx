"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { AlertCircle, ExternalLink, MoreHorizontal, Undo2, X } from "@/components/icons";
import { TillPage } from "@/components/till/TillPage";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { restMoney } from "@/lib/merchant/format";
import { before, dueIn, inStage, NEXT, pieces, STAGE_TITLE, STAGES, type OpenStage } from "@/lib/store/queue";
import { clock, inline, moment } from "@/lib/store/times";
import type { Queue, QueueOrder, Stage } from "@/lib/store/types";
import { changeQueue, refreshQueue, replaceOrder, useQueue } from "@/lib/store/useQueue";
import { TillError, tillFetch } from "@/lib/till/browser";
import { useScreenAwake } from "@/lib/till/useScreenAwake";
import { cn } from "@/lib/utils";
import { CancelDialog } from "./CancelDialog";
import { FinishedOrders } from "./FinishedOrders";
import { StoreControls } from "./StoreControls";

type Props = { shop: string; first: Queue; maySell: boolean; mayRefund: boolean };

// Seconds now, ticking slowly: enough for "In 4 min".
function useNow() {
  const [now, setNow] = useState(0);
  useEffect(() => {
    const tick = () => setNow(Date.now() / 1000);
    tick();
    const timer = setInterval(tick, 10_000);
    return () => clearInterval(timer);
  }, []);
  return now;
}

const failed = (error: unknown) => toast.error(error instanceof TillError ? error.message : "Something went wrong.");

export function OrderQueue({ shop, first, maySell, mayRefund }: Props) {
  const { queue, reached } = useQueue(shop, first);
  const { store, orders } = queue ?? first;
  const now = useNow();
  const [cancelling, setCancelling] = useState<QueueOrder | null>(null);
  const [finished, setFinished] = useState(false);
  useScreenAwake(orders.length > 0);
  if (!store) return null;

  async function move(order: QueueOrder, stage: Stage, undo = false) {
    // Shown at once: staff tap and turn to the next cup.
    changeQueue((now) => ({ ...now, orders: stage === "collected" ? now.orders.filter(({ id }) => id !== order.id) : now.orders.map((one) => (one.id === order.id ? { ...one, state: stage } : one)) }));
    try {
      replaceOrder(await tillFetch<QueueOrder>(shop, `/orders/${order.id}`, { method: "POST", body: { stage } }));
      if (stage === "collected" && !undo) {
        toast.success(`${order.number} handed over`, { action: { label: "Undo", onClick: () => void move({ ...order, state: "collected" }, "ready", true).then(refreshQueue) } });
      }
    } catch (error) {
      failed(error);
      void refreshQueue();
    }
  }

  return (
    <TillPage title="Online orders" className="max-w-7xl" action={<StoreControls shop={shop} store={store} mayChange={maySell} />}>
      {!reached && (
        <Alert variant="destructive" role="status">
          <AlertCircle />
          <AlertDescription>No connection. New orders show once it is back.</AlertDescription>
        </Alert>
      )}
      <div className="grid items-start gap-x-8 gap-y-10 lg:grid-cols-3">
        {STAGES.map((stage) => (
          <Column key={stage} stage={stage} orders={inStage(orders, stage)} now={now} zone={store.time_zone} maySell={maySell} mayRefund={mayRefund} onMove={(order, to) => void move(order, to)} onCancel={setCancelling} />
        ))}
      </div>
      {orders.length === 0 && store.published && (
        <p className="text-muted-foreground text-center text-sm">
          Orders come in from{" "}
          <Link href={`/s/${store.slug}`} target="_blank" className="text-foreground underline underline-offset-4">
            your store <ExternalLink className="inline size-3.5" aria-hidden />
          </Link>
          . This screen rings when one arrives.
        </p>
      )}
      <section aria-label="Finished orders">
        <Button variant="ghost" aria-expanded={finished} onClick={() => setFinished(!finished)}>
          {finished ? "Hide finished orders" : "Show finished orders"}
        </Button>
        {finished && <FinishedOrders shop={shop} now={now} zone={store.time_zone} maySell={maySell} mayRefund={mayRefund} onBack={(order) => void move(order, "ready", true).then(refreshQueue)} />}
      </section>
      <CancelDialog
        shop={shop}
        order={cancelling}
        onClose={() => setCancelling(null)}
        onCancelled={(order) => {
          replaceOrder(order);
          toast.success(`${order.number} is cancelled and refunded`);
        }}
      />
    </TillPage>
  );
}

type ColumnProps = {
  stage: OpenStage;
  orders: QueueOrder[];
  now: number;
  zone: string;
  maySell: boolean;
  mayRefund: boolean;
  onMove: (order: QueueOrder, stage: Stage) => void;
  onCancel: (order: QueueOrder) => void;
};

const NOTHING: Record<OpenStage, string> = { new: "No new orders", preparing: "Nothing in the making", ready: "Nothing waiting to be picked up" };

function Column({ stage, orders, ...rest }: ColumnProps) {
  return (
    <section aria-label={STAGE_TITLE[stage]} className="min-w-0">
      <h2 className="mb-4 flex items-baseline gap-2 border-t pt-4 text-lg font-semibold tracking-tight">
        {STAGE_TITLE[stage]} <span className="text-muted-foreground tabular font-normal">{orders.length}</span>
      </h2>
      {orders.length ? (
        <ul className="grid gap-3">
          {orders.map((order) => (
            <Ticket key={order.id} order={order} stage={stage} {...rest} />
          ))}
        </ul>
      ) : (
        <p className="text-muted-foreground py-2">{NOTHING[stage]}</p>
      )}
    </section>
  );
}

function Ticket({ order, stage, now, zone, maySell, mayRefund, onMove, onCancel }: Omit<ColumnProps, "orders"> & { order: QueueOrder }) {
  const { text, late } = now ? dueIn(order, now) : { text: null, late: false };
  const back = before(stage);
  const menu = maySell && (back !== null || mayRefund);
  return (
    <li className={cn("bg-accent rounded-[1.25rem] p-5", stage === "new" && "row-in", late && "ring-destructive ring-2")} data-testid={`ticket-${order.number}`}>
      <div className="flex items-start gap-3">
        <div className="min-w-0 flex-1">
          <p className="font-display tabular text-4xl leading-none">{order.number}</p>
          <p className="mt-1.5 font-medium break-words">{order.customer}</p>
        </div>
        <p className="text-right text-sm">
          <span className="tabular block font-semibold">{now ? moment(order.ready_by * 1000, zone, now * 1000) : clock(order.ready_by * 1000, zone)}</span>
          {text && <span className={late ? "text-destructive font-medium" : "text-muted-foreground"}>{text}</span>}
        </p>
        {menu && (
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button variant="ghost" size="icon" className="-mt-1 -mr-2" aria-label={`More for ${order.number}`}>
                <MoreHorizontal />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              {back && (
                <DropdownMenuItem onSelect={() => onMove(order, back)}>
                  <Undo2 /> Back to {inline(STAGE_TITLE[back as OpenStage])}
                </DropdownMenuItem>
              )}
              {mayRefund && (
                <DropdownMenuItem onSelect={() => onCancel(order)}>
                  <X /> Cancel and refund
                </DropdownMenuItem>
              )}
            </DropdownMenuContent>
          </DropdownMenu>
        )}
      </div>
      <ul className="border-foreground/12 mt-4 space-y-2 border-t pt-4">
        {order.lines.map((line, i) => (
          <li key={i} className="flex gap-3 text-lg leading-snug">
            <span className="tabular w-7 shrink-0 font-semibold">{line.quantity}×</span>
            <span className="min-w-0">
              <span className="font-medium break-words">{line.name}</span>
              {line.detail && <span className="text-muted-foreground block text-base break-words">{line.detail}</span>}
            </span>
          </li>
        ))}
      </ul>
      {order.note && <p className="mt-4 rounded-[0.875rem] bg-[#f7e8ae] p-3 font-medium text-pretty break-words text-[#161a17]">{order.note}</p>}
      {order.refunded > 0 && <p className="text-destructive mt-3 text-sm font-medium">{restMoney(order.refunded, order.currency)} was refunded</p>}
      <div className="mt-4 flex items-center justify-between gap-3">
        <span className="text-muted-foreground tabular text-sm">
          {pieces(order)} {pieces(order) === 1 ? "item" : "items"}, {restMoney(order.total, order.currency)} paid
        </span>
        {maySell && (
          <Button size="xl" className="min-w-32" variant={stage === "new" ? "default" : stage === "ready" ? "outline" : "default"} onClick={() => onMove(order, NEXT[stage].stage)}>
            {NEXT[stage].label}
            <span className="sr-only"> {order.number}</span>
          </Button>
        )}
      </div>
    </li>
  );
}
