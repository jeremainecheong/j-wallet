"use client";

// What the checkout shows. The steps between them are in Checkout.tsx.
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { ArtIcon, type ArtIconName } from "@/components/art-icons";
import { Coin } from "@/components/brand/Coin";
import { MerchantAvatar } from "@/components/buyer/MerchantAvatar";
import { PocketFront } from "@/components/buyer/Pocket";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { GiftReady } from "@/components/gifts/GiftReady";
import { PrepaidHere } from "@/components/deals/PrepaidHere";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { ArrowRight, Award, CreditCard, Layers, Wallet } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { RadioGroupItem } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import type { FundingOption, FundingPlan, Order, PaymentAttempt } from "@/graphql/checkout";
import { backTo } from "@/lib/deals";
import { covers, formatMoney, type Money } from "@/lib/money";
import { returnLink } from "@/lib/returnUrl";
import { scannedPath } from "@/lib/scan";
import { afterReward, isZero, offerText } from "@/lib/rewards";
import { taxRows, taxText } from "@/lib/taxText";
import { cn } from "@/lib/utils";
import { HearFromShop } from "@/components/buyer/HearFromShop";
import { CheckYours } from "@/components/books/CheckYours";
import { rememberedAttempt } from "@/lib/buyerSession";
import { PaidReward } from "@/components/rewards/PaidReward";
import type { OrderReward, RewardOutcome, RewardProgram } from "@/graphql/rewards";

// Buyer surfaces sit on space, not borders (DESIGN.md).
export const SURFACE = "surface border-0";

// Before the code took anything off.
export function fullPrice({ amount, discount }: Order): Money {
  return discount ? { ...amount, amountMinor: String(BigInt(amount.amountMinor) + BigInt(discount.amount.amountMinor)) } : amount;
}

function orderRef(order: Order) {
  return order.merchantReference || `#${order.id.slice(0, 8)}`;
}

// "Order #1048", without doubling the word when the merchant's reference already starts with it. An order from a payment
// link is named after what it sells, and so is money paid ahead.
function orderLine(order: Order) {
  if (order.paymentLinkId || order.prepaidKind) return orderRef(order);
  const ref = orderRef(order);
  return /^(order|invoice)\b/i.test(ref) ? ref : `Order ${ref}`;
}

export const STATUS_LABEL = { CREATED: "Awaiting payment", APPROVED: "Processing", COMPLETED: "Paid", VOIDED: "Cancelled" } as const;

export function Payee({ name, order }: { name: string | null; order: Order }) {
  return (
    <div className="flex items-center gap-3">
      <MerchantAvatar name={name} className="ring-2 ring-white/40" />
      <div className="min-w-0">
        <h1 id="checkout-title" tabIndex={-1} className="truncate font-medium outline-none">
          {name ? `Pay ${name}` : "Pay this order"}
        </h1>
        <p className="truncate text-sm text-white/70">{orderLine(order)}</p>
      </div>
    </div>
  );
}

// payee is what is known before the rest has loaded, so nothing already on screen changes.
export function CheckoutSkeleton({ payee }: { payee?: React.ReactNode }) {
  return (
    <Card aria-busy="true" aria-label="Loading order" className={cn(SURFACE, "overflow-hidden pt-0")}>
      <div className="bg-brand space-y-7 p-6 pb-7 text-white">
        {payee ?? (
          <div className="flex items-center gap-3">
            <Skeleton className="size-10 rounded-full bg-white/15" />
            <Skeleton className="h-5 w-40 bg-white/15" />
          </div>
        )}
        <Skeleton className="h-14 w-48 bg-white/15" />
      </div>
      <CardContent className="space-y-3">
        <Skeleton className="h-4 w-20" />
        <Skeleton className="h-18 w-full rounded-2xl" />
        <Skeleton className="h-18 w-full rounded-2xl" />
        <Skeleton className="mt-6 h-13 w-full rounded-full" />
      </CardContent>
    </Card>
  );
}

export function StatusCard({
  art,
  title,
  children,
  action,
  role,
}: {
  art: ArtIconName;
  title: string;
  children: React.ReactNode;
  action?: React.ReactNode;
  role?: string;
}) {
  return (
    <Card role={role} className={SURFACE}>
      <CardHeader className="items-center text-center">
        <ArtIcon name={art} className="mx-auto mb-2 size-32" />
        <CardTitle className="font-display text-2xl">
          <h1>{title}</h1>
        </CardTitle>
        <CardDescription>{children}</CardDescription>
      </CardHeader>
      {action && <CardFooter className="justify-center">{action}</CardFooter>}
    </Card>
  );
}

// Paid: the shop's coin drops into the pocket, then the receipt feeds out of it.
// Opened by a checkout on a shop's website, to pay from a balance. That page is waiting.
export const isPaymentWindow = () => typeof window !== "undefined" && new URLSearchParams(window.location.search).has("window");

export function Paid({
  name,
  order,
  payment,
  attempt,
  plan,
  guest,
  offer,
  outcome,
  kept,
  onDone,
}: {
  name: string;
  order: Order;
  payment: { id: string; amount: Order["amount"] } | null;
  attempt: PaymentAttempt | null;
  plan: FundingPlan | null;
  // Paid without signing in: the address the receipt went to, or empty.
  guest: { email: string } | null;
  offer: OrderReward | null;
  // What paying did for the buyer's reward.
  outcome: RewardOutcome | null;
  // What stays on a guest's gift card.
  kept: Money | null;
  // On a shop's own website: closes the checkout.
  onDone?: () => void;
}) {
  const authorized = attempt?.status === "AUTHORIZED";
  const used = attempt?.reward ?? (outcome && !isZero(outcome.used) ? outcome.used : null);
  const ahead = order.prepaid ?? null;
  const rest = afterReward(afterReward(order.amount, ahead ?? { ...order.amount, amountMinor: "0" }), used ?? { ...order.amount, amountMinor: "0" });
  const free = isZero(rest);
  // Covered by what was paid ahead alone, that is what was paid.
  const allAhead = ahead !== null && free && !used;
  const amount = formatMoney(allAhead ? ahead : rest);
  // Took a deal on the way to paying for something: back to that first.
  const [onward] = useState(() => backTo(window.location.search));
  const [guestToken] = useState(() => rememberedAttempt(order.id)?.guestToken);
  // An order from a shop's jwallet store goes on: the same button leads to how far it is.
  const own = order.returnUrl ? scannedPath(order.returnUrl, window.location.origin) : null;
  const follow = own?.startsWith("/o/") ? own : null;
  const back = onward ?? (follow ? null : returnLink(order.returnUrl, order.id));
  const finish = onDone ?? (isPaymentWindow() ? () => window.close() : null);
  const heading = useRef<HTMLHeadingElement>(null);
  // The form that had focus is gone, so say the outcome and start from here.
  useEffect(() => heading.current?.focus({ preventScroll: true }), []);
  const off = order.discount;
  const priced: [string, string][] = off || used || (ahead && !allAhead) ? [["Price", formatMoney(fullPrice(order))]] : [];
  if (off) priced.push([off.code, `−${formatMoney(off.amount)}`]);
  if (ahead && !allAhead) priced.push([guest ? "Gift card" : "Paid ahead", `−${formatMoney(ahead)}`]);
  if (used) priced.push(["Your reward", `−${formatMoney(used)}`]);
  const paidWith: [string, string][] =
    plan && attempt
      ? [
          ["From your balance", formatMoney(plan.walletAmount)],
          ["On your card", formatMoney(plan.cardAmount)],
        ]
      : [
          // Paid in another window, or before this page was opened: how is not known here.
          ...(allAhead ? ([["Paid with", guest ? "Gift card" : "What you paid ahead"]] as [string, string][]) : free || (!payment && !attempt) ? [] : ([["Paid with", payment ? "jwallet balance" : "Card"]] as [string, string][])),
        ];
  return (
    <div className={cn("text-center", onDone && "px-5 pt-5 pb-3")}>
      <div className="relative mx-auto h-44 w-40" aria-hidden>
        <span className="coin-drop absolute inset-x-0 top-3 mx-auto block w-fit">
          <Coin name={name} className="size-26 text-[2.6rem]" />
        </span>
        <PocketFront className="h-24 [--sag:0.95rem]" />
      </div>
      <h1 ref={heading} tabIndex={-1} className="font-display rise-in mt-6 text-[2.5rem] big-text:text-4xl leading-[1.1] text-balance outline-none" style={{ "--i": 6 } as React.CSSProperties}>
        {authorized ? "Payment authorized" : free && !ahead ? "This one was on them." : "Paid. That was it."}
      </h1>
      <p className="text-muted-foreground rise-in mx-auto mt-3 max-w-xs text-pretty" style={{ "--i": 7 } as React.CSSProperties}>
        {authorized ? `${name} takes the ${amount} when your order ships.` : ahead && free ? `${guest ? "Your gift card" : "What you paid ahead"} ${used ? "and your reward covered" : "covered"} it at ${name}.` : free ? `Your reward covered it at ${name}.` : `${amount} is with ${name}.`}
        {kept && !isZero(kept) && ` Your gift card still has ${formatMoney(kept)}.`}
        {guest?.email && ` Your receipt is on its way to ${guest.email}.`}
      </p>
      {order.prepaidKind === "GIFT_CARD" && (
        <div className="mt-7">
          <GiftReady orderId={order.id} />
        </div>
      )}
      <div className="mt-7 -mb-3 empty:hidden">
        <PaidReward orderId={order.id} ask={allAhead && !guest} offer={offer} outcome={outcome} email={guest?.email} />
      </div>
      <div className="relative mt-7">
        <div aria-hidden className="relative z-10 mx-2 h-3 rounded-full bg-gradient-to-b from-neutral-950 to-neutral-700 ring-1 ring-black/10 dark:ring-white/15" />
        <div className="-mt-1.5 overflow-hidden px-6 pb-8">
          <div className="print [--stamp-delay:2.15s]">
            <ReceiptPaper
              className="text-left"
              name={name}
              coin={<ReceiptCoin name={name} />}
              amount={amount}
              rows={[[order.paymentLinkId || order.prepaidKind ? "For" : "Order", orderRef(order).replace(/^order\s+/i, "")], ...priced, ...taxRows(order), ...paidWith, ["Status", authorized ? "Authorized" : "Paid"]]}
              reference={payment?.id ?? attempt?.id ?? order.id}
              stamp={authorized ? undefined : free ? "On us" : "Paid"}
            />
          </div>
        </div>
      </div>
      {!authorized && (!guest || guestToken) && <CheckYours of={guest ? { guestToken } : { orderId: order.id }} className="mb-6" />}
      {!guest && !onDone && order.prepaidKind !== "GIFT_CARD" && <PrepaidHere orderId={order.id} name={name} />}
      {!finish && follow && (
        <Button asChild size="xl" className="mb-2 w-full">
          <Link href={follow}>
            Follow your order <ArrowRight />
          </Link>
        </Button>
      )}
      {!guest && <HearFromShop orderId={order.id} />}
      {finish ? (
        <Button size="xl" className={cn("mb-2 w-full", onDone && "sticky bottom-3 z-20")} onClick={finish}>
          {onDone ? "Done" : `Back to ${name}`}
        </Button>
      ) : back ? (
        <Button asChild size="xl" className="mb-2 w-full">
          <a href={back}>
            {onward ? "Back to what you were paying for" : `Back to ${name}`} <ArrowRight />
          </a>
        </Button>
      ) : null}
      <Button asChild size="xl" variant={back || follow || finish ? "ghost" : "default"} className="h-auto min-h-13 w-full whitespace-normal">
        <Link href="/wallet" target={onDone && "_blank"}>
          {guest ? "Get a wallet and pay in one tap next time" : back || follow ? "View your wallet" : "Back to your wallet"} {!back && !follow && !finish && <ArrowRight />}
        </Link>
      </Button>
    </div>
  );
}

const STATUS_VARIANT = { CREATED: "secondary", APPROVED: "info", COMPLETED: "success", VOIDED: "outline" } as const;

export function OrderSummary({ order }: { order: Order }) {
  return (
    <dl className="bg-muted/60 divide-border/60 divide-y rounded-xl text-sm">
      <div className="flex items-center justify-between gap-4 px-4 py-2.5">
        <dt className="text-muted-foreground">{order.paymentLinkId || order.prepaidKind ? "For" : "Order"}</dt>
        <dd className="truncate font-medium">{orderRef(order)}</dd>
      </div>
      <div className="flex items-center justify-between gap-4 px-4 py-2.5">
        <dt className="text-muted-foreground">Amount</dt>
        <dd className="tabular font-medium">{formatMoney(order.amount)}</dd>
      </div>
      {order.discount && (
        <div className="flex items-center justify-between gap-4 px-4 py-2.5">
          <dt className="text-muted-foreground">Taken off</dt>
          <dd className="font-medium break-all">
            {formatMoney(order.discount.amount)} with {order.discount.code}
          </dd>
        </div>
      )}
      <div className="flex items-center justify-between gap-4 px-4 py-2.5">
        <dt className="text-muted-foreground">Status</dt>
        <dd>
          <Badge variant={STATUS_VARIANT[order.status]}>{STATUS_LABEL[order.status]}</Badge>
        </dd>
      </div>
    </dl>
  );
}

// note replaces the usual hint, where nothing is paid right now.
export function FundingOptionRow({ option, amount, checked, note }: { option: FundingOption; amount: Order["amount"]; checked: boolean; note?: string }) {
  const id = `funding-${option.kind.toLowerCase()}`;
  const wallet = option.kind === "WALLET";
  const split = option.kind === "SPLIT";
  const Icon = wallet ? Wallet : split ? Layers : CreditCard;
  const label = wallet ? "jwallet balance" : split ? "Balance + card" : "Card";
  const hint =
    note ??
    (split && option.walletAmount && option.cardAmount
      ? `${formatMoney(option.walletAmount)} from your balance, ${formatMoney(option.cardAmount)} on a card`
      : wallet
        ? option.available && covers(option.available, amount)
          ? `Leaves ${formatMoney({ ...amount, amountMinor: String(BigInt(option.available.amountMinor) - BigInt(amount.amountMinor)) })}`
          : null
        : "A saved card or a new one");
  return (
    <Label
      htmlFor={id}
      className={cn(
        "hover:bg-muted/60 flex min-h-16 cursor-pointer items-center gap-3 rounded-2xl border p-4 font-normal transition-[color,background,box-shadow]",
        checked && "border-primary bg-primary/5 ring-primary/15 ring-4 hover:bg-primary/5",
        !option.enabled && "cursor-not-allowed opacity-60 hover:bg-transparent",
      )}
    >
      <RadioGroupItem id={id} value={option.kind} disabled={!option.enabled} aria-label={label} />
      <Icon className="text-muted-foreground size-5" aria-hidden />
      <span className="flex flex-1 flex-col gap-0.5">
        <span className="font-medium">{label}</span>
        {!option.enabled && option.disabledReason ? (
          <span className="text-muted-foreground text-xs">{option.disabledReason}</span>
        ) : (
          hint && <span className="text-muted-foreground text-xs">{hint}</span>
        )}
      </span>
      {wallet && option.available && <span className="tabular text-muted-foreground text-sm">{formatMoney(option.available)}</span>}
    </Label>
  );
}

const listed = (parts: (string | null | undefined | false)[]) => new Intl.ListFormat("en-US").format(parts.filter((part): part is string => Boolean(part)));

// Who is paid, for what and how much. children replaces the amount, for a link where the buyer types it.
export function PayHeader({
  name,
  order,
  description,
  due = order.amount,
  prepaid,
  byCard = false,
  reward,
  offer,
  children,
}: {
  name: string | null;
  order: Order;
  description?: string | null;
  // What is left to pay once prepaid money and a reward are taken off the amount.
  due?: Money;
  prepaid?: Money | null;
  // That is from gift cards, by someone without an account.
  byCard?: boolean;
  reward?: Money | null;
  // Named before sign-in, when there is nothing to choose yet.
  offer?: RewardProgram | null;
  children?: React.ReactNode;
}) {
  return (
    <CardHeader className="bg-brand sheen gap-6 px-6 pt-6 pb-7 text-white">
      <Payee name={name} order={order} />
      {description && <p className="text-[0.95rem] text-pretty text-white/80">{description}</p>}
      {children ?? (
        <div className="space-y-2">
          <CardDescription className="text-xs font-semibold tracking-[0.12em] text-white/70 uppercase">Amount due</CardDescription>
          <CardTitle className="text-[3.4rem] big-text:text-[13vw] leading-none font-semibold tracking-[-0.035em]">
            <RollingMoney amount={due} testId="amount-due" />
          </CardTitle>
          {(reward || prepaid || order.discount) && (
            <p className="text-sm text-white/75">
              {formatMoney(fullPrice(order))} less{" "}
              {listed([
                order.discount && `${formatMoney(order.discount.amount)} with ${order.discount.code}`,
                prepaid && `${formatMoney(prepaid)} ${byCard ? "from your gift card" : "you paid ahead"}`,
                reward && `your ${formatMoney(reward)} reward`,
              ])}
            </p>
          )}
          {taxText(order) && <p className="text-sm text-white/75">{taxText(order)}</p>}
        </div>
      )}
      {offer && (
        <p className="flex items-center gap-2 border-t border-white/15 pt-4 text-sm font-medium" data-testid="preview-reward">
          <Award className="size-5 shrink-0" aria-hidden /> {offerText(offer)}
        </p>
      )}
    </CardHeader>
  );
}
