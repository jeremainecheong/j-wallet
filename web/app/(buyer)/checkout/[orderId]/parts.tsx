"use client";

// What the checkout shows. The steps between them are in Checkout.tsx.
import Image from "next/image";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import handingOver from "@/public/art/photos/handing-over.webp";
import { ArtIcon, type ArtIconName } from "@/components/art-icons";
import { MerchantAvatar } from "@/components/buyer/MerchantAvatar";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { GiftReady } from "@/components/gifts/GiftReady";
import { PrepaidHere } from "@/components/deals/PrepaidHere";
import { ReceiptLines } from "@/components/buyer/ReceiptLines";
import { ArrowRight, Check, CreditCard, Layers, Wallet } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { RadioGroupItem } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import type { FundingOption, FundingPlan, Order, PaymentAttempt } from "@/graphql/checkout";
import { backTo } from "@/lib/deals";
import { covers, formatMoney, type Money } from "@/lib/money";
import { returnLink } from "@/lib/returnUrl";
import { scannedPath } from "@/lib/scan";
import { afterReward, isZero } from "@/lib/rewards";
import { taxRows, taxText } from "@/lib/taxText";
import { cn } from "@/lib/utils";
import { HearFromShop } from "@/components/buyer/HearFromShop";
import { CheckYours } from "@/components/books/CheckYours";
import { rememberedAttempt } from "@/lib/buyerSession";
import { PaidReward } from "@/components/rewards/PaidReward";
import type { OrderReward, RewardOutcome } from "@/graphql/rewards";

// How wide a checkout may get: one column on a phone, two beside each other on a computer.
export const CHECKOUT = "mx-auto w-full max-w-md lg:max-w-none";

// What is bought on the left and paying for it on the right, as soon as there is room for both. In a window on a shop's own
// page there never is.
export function Sides({ panel, children }: { panel: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="@container">
      <div className="grid items-start gap-x-16 gap-y-7 @3xl:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
        {panel}
        <div className="min-w-0">{children}</div>
      </div>
    </div>
  );
}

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
    <div className="flex items-center gap-3.5">
      <MerchantAvatar name={name} className="size-13 text-2xl" />
      <div className="min-w-0">
        <h1 id="checkout-title" tabIndex={-1} className="truncate text-[1.05rem] font-semibold outline-none">
          {name ? `Pay ${name}` : "Pay this order"}
        </h1>
        <p className="text-vault-muted truncate">{orderLine(order)}</p>
      </div>
    </div>
  );
}

// payee is what is known before the rest has loaded, so nothing already on screen changes.
export function CheckoutSkeleton({ payee }: { payee?: React.ReactNode }) {
  return (
    <div aria-busy="true" aria-label="Loading order">
      <Sides
        panel={
          <div className={PANEL}>
            <PanelPhoto />
            <div className={cn(PANEL_INSIDE, "space-y-7")}>
              {payee ?? (
                <div className="flex items-center gap-3.5">
                  <Skeleton className="size-13 rounded-[28%] bg-white/10" />
                  <Skeleton className="h-5 w-40 bg-white/10" />
                </div>
              )}
              <Skeleton className="h-16 w-56 bg-white/10 @3xl:h-20" />
            </div>
          </div>
        }
      >
        <Skeleton className="h-8 w-64" />
        <div className="mt-6 grid grid-cols-2 gap-3">
          <Skeleton className="h-18 rounded-[0.875rem]" />
          <Skeleton className="h-18 rounded-[0.875rem]" />
        </div>
        <Skeleton className="mt-6 h-14 w-full rounded-full" />
      </Sides>
    </div>
  );
}

const PANEL = "bg-vault overflow-hidden rounded-[1.75rem]";
const PANEL_INSIDE = "p-5 @md:p-7 @3xl:px-9 @3xl:py-8";

// Only beside the form. On a phone the amount and the button matter more.
const PanelPhoto = () => <Image src={handingOver} alt="" sizes="35rem" className="hidden h-68 w-full object-cover object-[50%_58%] @3xl:block" />;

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
    <div role={role} className="mx-auto flex max-w-md flex-col items-center px-4 py-8 text-center md:py-14">
      <ArtIcon name={art} className="mb-5" />
      <h1 className="font-display text-3xl text-balance">{title}</h1>
      <p className="text-muted-foreground mt-2.5 text-pretty">{children}</p>
      {action && <div className="mt-7">{action}</div>}
    </div>
  );
}

// Opened by a checkout on a shop's website, to pay from a balance. That page is waiting.
export const isPaymentWindow = () => typeof window !== "undefined" && new URLSearchParams(window.location.search).has("window");

export const PAID_TICK = "pop-in bg-success text-success-foreground grid size-16 place-items-center rounded-full [&_svg]:size-8";

// Paid: what it was, and the shop's own card with the stamp it just left.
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
  useEffect(() => {
    window.scrollTo({ top: 0 });
    heading.current?.focus({ preventScroll: true });
  }, []);
  const off = order.discount;
  const priced: [string, string][] = off || used || (ahead && !allAhead) ? [["Price", formatMoney(fullPrice(order))]] : [];
  if (off) priced.push([off.code, `−${formatMoney(off.amount)}`]);
  if (ahead && !allAhead) priced.push([guest ? "Gift card" : "Paid ahead", `−${formatMoney(ahead)}`]);
  if (used) priced.push(["Your reward", `−${formatMoney(used)}`]);
  const split: [string, string][] =
    plan && attempt
      ? [
          ["From your balance", formatMoney(plan.walletAmount)],
          ["On your card", formatMoney(plan.cardAmount)],
        ]
      : [];
  // Paid in another window, or before this page was opened: how is not known here.
  const how = allAhead ? (guest ? "with a gift card" : "with what you paid ahead") : free || split.length || (!payment && !attempt) ? "" : payment ? "from your balance" : "by card";
  const main = follow ?? back;
  return (
    <div className={cn("@container", onDone && "px-1 pt-1 pb-3")}>
      <div className="grid items-start gap-x-16 gap-y-7 @3xl:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)] @3xl:grid-rows-[auto_1fr]">
        <div className="min-w-0 @3xl:pt-6">
          <span aria-hidden className={PAID_TICK}>
            <Check />
          </span>
          <h1 ref={heading} tabIndex={-1} className="font-display rise-in mt-5 text-[2.9rem] leading-[1.04] text-balance outline-none big-text:text-4xl @3xl:text-[3.75rem]">
            {authorized ? "Payment authorized" : free && !ahead ? "This one was on them." : `Paid ${amount}`}
          </h1>
          <p className="rise-in text-muted-foreground mt-3 text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            {authorized ? `${name} takes the ${amount} when your order ships.` : ahead && free ? `${guest ? "Your gift card" : "What you paid ahead"} ${used ? "and your reward covered" : "covered"} it at ${name}.` : free ? `Your reward covered it at ${name}.` : `It is with ${name}.`}
            {kept && !isZero(kept) && ` Your gift card still has ${formatMoney(kept)}.`}
            {guest?.email && ` Your receipt is on its way to ${guest.email}.`}
          </p>
        </div>
        <div className="min-w-0 @3xl:col-start-2 @3xl:row-span-2 @3xl:row-start-1">
          <PaidReward orderId={order.id} ask={allAhead && !guest} name={name} offer={offer} outcome={outcome} email={guest?.email} />
        </div>
        <div className="min-w-0 space-y-6">
          {order.prepaidKind === "GIFT_CARD" && <GiftReady orderId={order.id} />}
          <ReceiptLines
            rows={[[order.paymentLinkId || order.prepaidKind ? "For" : "Order", orderRef(order).replace(/^order\s+/i, "")], ...priced, ...taxRows(order), ...split]}
            total={[authorized ? "Authorized" : `Paid ${how}`.trim(), amount]}
            reference={payment?.id ?? attempt?.id ?? order.id}
          />
          {!authorized && (!guest || guestToken) && <CheckYours of={guest ? { guestToken } : { orderId: order.id }} />}
          <div className="space-y-2">
            {finish ? (
              <Button size="xl" className={cn("w-full", onDone && "sticky bottom-3 z-20")} onClick={finish}>
                {onDone ? "Done" : `Back to ${name}`}
              </Button>
            ) : follow ? (
              <Button asChild size="xl" className="w-full">
                <Link href={follow}>
                  Follow your order <ArrowRight />
                </Link>
              </Button>
            ) : back ? (
              <Button asChild size="xl" className="w-full">
                <a href={back}>
                  {onward ? "Back to what you were paying for" : `Back to ${name}`} <ArrowRight />
                </a>
              </Button>
            ) : null}
            <Button asChild size="xl" variant={main || finish ? "ghost" : guest ? "outline" : "default"} className="h-auto min-h-13 w-full whitespace-normal">
              <Link href="/wallet" target={onDone && "_blank"}>
                {guest ? "Get a wallet and pay in one tap next time" : main ? "View your wallet" : "Back to your wallet"} {!main && !finish && <ArrowRight />}
              </Link>
            </Button>
          </div>
          {!guest && !onDone && order.prepaidKind !== "GIFT_CARD" && <PrepaidHere orderId={order.id} name={name} />}
          {!guest && <HearFromShop orderId={order.id} />}
        </div>
      </div>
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

// A way of paying, beside the others.
export const TILE = "flex min-h-18 flex-col items-start justify-center gap-0.5 rounded-[0.875rem] border border-input px-4 py-3 text-left text-base leading-snug transition-colors";
export const TILE_ON = "border-primary bg-vault shadow-[inset_0_0_0_1px_var(--primary)]";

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
          : option.available && `${formatMoney(option.available)} there`
        : "Saved or new");
  return (
    <Label
      htmlFor={id}
      className={cn(
        TILE,
        "has-focus-visible:ring-ring/50 relative cursor-pointer font-normal has-focus-visible:ring-[3px]",
        checked ? TILE_ON : "hover:bg-muted",
        !option.enabled && "cursor-not-allowed opacity-60 hover:bg-transparent",
      )}
    >
      {/* The filled tile is the choice, so the dot is only there for a keyboard and a screen reader. */}
      <RadioGroupItem id={id} value={option.kind} disabled={!option.enabled} aria-label={label} className="absolute opacity-0" />
      <span className="flex w-full items-center justify-between gap-2 font-semibold">
        {label} <Icon className="text-muted-foreground hidden size-5 shrink-0 @md:block" aria-hidden />
      </span>
      <span className="text-muted-foreground text-sm">{!option.enabled && option.disabledReason ? option.disabledReason : hint}</span>
    </Label>
  );
}

const listed = (parts: (string | null | undefined | false)[]) => new Intl.ListFormat("en-US").format(parts.filter((part): part is string => Boolean(part)));

// Who is paid, for what and how much. children replaces the amount, for a link where the buyer types it; below belongs to the
// amount because it changes it, and strip is the shop's own card along the bottom.
export function PayPanel({
  name,
  order,
  description,
  due = order.amount,
  prepaid,
  byCard = false,
  reward,
  below,
  strip,
  children,
  testId,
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
  below?: React.ReactNode;
  strip?: React.ReactNode;
  children?: React.ReactNode;
  testId?: string;
}) {
  // $12,345.00 has to fit as well.
  const long = formatMoney(due).length > 8;
  return (
    <section aria-labelledby="checkout-title" className={PANEL} data-testid={testId}>
      <PanelPhoto />
      <div className={cn(PANEL_INSIDE, "space-y-6")}>
        <Payee name={name} order={order} />
        {description && <p className="text-pretty">{description}</p>}
        {children ?? (
          <div>
            <p className="text-vault-muted">Amount due</p>
            <p className={cn("mt-1 text-[3.75rem] leading-none font-[650] tracking-[-0.045em] big-text:text-[13vw]", long ? "@max-sm:text-5xl @3xl:text-[4.25rem]" : "@3xl:text-[5.25rem]")}>
              <RollingMoney amount={due} testId="amount-due" />
            </p>
            {(reward || prepaid || order.discount) && (
              <p className="text-vault-muted mt-3">
                {formatMoney(fullPrice(order))} less{" "}
                {listed([
                  order.discount && `${formatMoney(order.discount.amount)} with ${order.discount.code}`,
                  prepaid && `${formatMoney(prepaid)} ${byCard ? "from your gift card" : "you paid ahead"}`,
                  reward && `your ${formatMoney(reward)} reward`,
                ])}
              </p>
            )}
            {taxText(order) && <p className="text-vault-muted mt-3">{taxText(order)}</p>}
          </div>
        )}
        {below && <div className="-mt-2 empty:hidden">{below}</div>}
      </div>
      {strip}
    </section>
  );
}
