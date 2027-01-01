"use client";

// The parts of checkout only a sale at the counter has: what was rung up, a tip, and the number to show once it is paid.
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { ReceiptLines } from "@/components/buyer/ReceiptLines";
import { ArrowRight, Check, Loader2 } from "@/components/icons";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { PrepaidHere } from "@/components/deals/PrepaidHere";
import { HearFromShop } from "@/components/buyer/HearFromShop";
import { PaidReward } from "@/components/rewards/PaidReward";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import type { OrderDiscount, TaxLine } from "@/graphql/checkout";
import type { OrderReward, RewardOutcome } from "@/graphql/rewards";
import { TILL_SALE_QUERY, type TillSale, type TillSaleData } from "@/graphql/tillSales";
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney, type Money } from "@/lib/money";
import { afterReward, isZero } from "@/lib/rewards";
import { taxName, taxRows, taxText } from "@/lib/taxText";
import { mostTip, tipChoices } from "@/lib/till/tip";
import { PAID_WITH } from "@/lib/till/types";
import { cn } from "@/lib/utils";
import { PAID_TICK } from "./parts";

const LINES_SHOWN = 4;

export function SaleHeader({
  sale,
  amount,
  prepaid,
  byCard,
  reward,
  discount,
  taxes,
  tip,
  disabled,
  onTip,
}: {
  sale: TillSale;
  // What is left to pay after the code, what was paid ahead and the reward.
  amount: Money;
  prepaid: Money | null;
  // That is from gift cards, by someone without an account.
  byCard: boolean;
  reward: Money | null;
  discount: OrderDiscount | null;
  // What is in the price as it stands: a code lowers it.
  taxes: TaxLine[];
  tip: number;
  disabled: boolean;
  onTip: (tip: number) => void;
}) {
  const more = sale.lines.length - LINES_SHOWN;
  return (
    <div className="space-y-6">
      <div>
        <p className="text-vault-muted">Amount due</p>
        <p className={cn("mt-1 text-[3.75rem] leading-none font-[650] tracking-[-0.045em] big-text:text-[13vw]", formatMoney(amount).length > 8 ? "@max-sm:text-5xl @3xl:text-[4.25rem]" : "@3xl:text-[5.25rem]")}>
          <RollingMoney amount={amount} testId="sale-total" />
        </p>
      </div>
      <ul className="space-y-1.5 border-t border-current/15 pt-5">
        {sale.lines.slice(0, LINES_SHOWN).map((line, i) => (
          <li key={i} className="flex justify-between gap-4">
            <span className="min-w-0 truncate">{lineName(line)}</span>
            <span className="tabular">{formatMoney(lineTotal(line))}</span>
          </li>
        ))}
        {more > 0 && <li>and {more} more</li>}
        {sale.taxAdded && (
          <li className="flex justify-between gap-4">
            <span className="min-w-0 truncate">{taxName(sale.taxes)}</span>
            <span className="tabular">{formatMoney(taxOnTop(sale))}</span>
          </li>
        )}
        {discount && (
          <li className="flex justify-between gap-4 font-semibold">
            <span className="min-w-0 break-all">{discount.code}</span>
            <span className="tabular">−{formatMoney(discount.amount)}</span>
          </li>
        )}
        {prepaid && (
          <li className="flex justify-between gap-4 font-semibold">
            <span>{byCard ? "Gift card" : "Paid ahead"}</span>
            <span className="tabular">−{formatMoney(prepaid)}</span>
          </li>
        )}
        {reward && (
          <li className="flex justify-between gap-4 font-semibold">
            <span>Your reward</span>
            <span className="tabular">−{formatMoney(reward)}</span>
          </li>
        )}
        {(discount || !sale.taxAdded) && taxText({ taxes }) && <li className="text-vault-muted">{taxText({ taxes })}</li>}
      </ul>
      {sale.tips && <TipPicker subtotal={sale.subtotal} tip={tip} disabled={disabled} onTip={onTip} />}
    </div>
  );
}

const lineName = ({ name, detail, quantity }: TillSale["lines"][number]) => `${quantity > 1 ? `${quantity} × ` : ""}${name}${detail ? `, ${detail}` : ""}`;
// Tax the shop adds to its prices, before any code: what the lines above it leave of the subtotal.
const taxOnTop = ({ subtotal, lines }: TillSale): Money => ({
  ...subtotal,
  amountMinor: String(BigInt(subtotal.amountMinor) - lines.reduce((sum, line) => sum + BigInt(lineTotal(line).amountMinor), BigInt(0))),
});
const lineTotal = ({ price, quantity }: TillSale["lines"][number]): Money => ({ ...price, amountMinor: String(BigInt(price.amountMinor) * BigInt(quantity)) });

const choiceStyle = (on: boolean) =>
  cn(
    "tabular big-text:px-2 min-h-12 rounded-[0.875rem] px-1 text-[0.95rem] font-semibold transition-colors outline-none focus-visible:ring-[3px] focus-visible:ring-ring/60 disabled:opacity-60",
    on ? "bg-foreground text-background" : "bg-card text-foreground hover:bg-foreground/8",
  );

// No tip is where everyone starts, and it is the same size as the rest.
function TipPicker({ subtotal, tip, disabled, onTip }: { subtotal: Money; tip: number; disabled: boolean; onTip: (tip: number) => void }) {
  const price = Number(subtotal.amountMinor);
  const choices = tipChoices(price);
  const money = (minor: number) => formatMoney({ ...subtotal, amountMinor: String(minor) });
  const [other, setOther] = useState(() => tip > 0 && !choices.some((choice) => choice.tip === tip));
  const [typed, setTyped] = useState(() => (other ? (tip / 100).toFixed(2) : ""));
  const parsed = Number(parseMoney(typed, subtotal.currency)?.amountMinor ?? 0);
  const problem = typed.trim() && !parsed && Number(typed) !== 0 ? "Enter an amount like 2 or 2.50" : parsed > mostTip(price) ? `${money(mostTip(price))} is the most you can add` : null;
  const choose = (next: number) => {
    setOther(false);
    setTyped("");
    onTip(next);
  };
  return (
    <fieldset disabled={disabled} className="min-w-0">
      <legend className="mb-3 font-semibold">Add a tip?</legend>
      <div className="big-text:grid-cols-2 grid grid-cols-5 gap-1.5">
        <button type="button" aria-pressed={!other && tip === 0} className={choiceStyle(!other && tip === 0)} onClick={() => choose(0)}>
          No tip
        </button>
        {choices.map((choice) => {
          const on = !other && tip === choice.tip;
          return (
            <button key={choice.tip} type="button" aria-pressed={on} className={choiceStyle(on)} onClick={() => choose(choice.tip)}>
              {choice.label ?? money(choice.tip).replace(/\.00$/, "")}
              {choice.label && <span className={cn("block text-sm font-normal", on ? "opacity-75" : "text-vault-muted")}>{money(choice.tip)}</span>}
            </button>
          );
        })}
        <button
          type="button"
          aria-pressed={other}
          className={choiceStyle(other)}
          onClick={() => {
            setOther(true);
            onTip(0);
          }}
        >
          Other
        </button>
      </div>
      {other && (
        <div className="mt-3">
          <label htmlFor="tip" className="sr-only">
            Your tip
          </label>
          <input
            id="tip"
            autoFocus
            inputMode="decimal"
            autoComplete="off"
            placeholder="2.50"
            maxLength={8}
            value={typed}
            aria-invalid={Boolean(problem) || undefined}
            aria-describedby="tip-problem"
            onChange={(event) => {
              const text = event.target.value.replace(/[^\d.]/g, "");
              setTyped(text);
              const next = Number(parseMoney(text, subtotal.currency)?.amountMinor ?? 0);
              onTip(next <= mostTip(price) ? next : 0);
            }}
            className="tabular bg-card border-input focus-visible:ring-ring/50 h-12 w-full rounded-[0.875rem] border px-4 text-lg outline-none placeholder:opacity-50 focus-visible:ring-[3px]"
          />
          <p id="tip-problem" role="status" className="text-vault-muted mt-1.5 min-h-5 text-sm">
            {problem}
          </p>
        </div>
      )}
    </fieldset>
  );
}

const RETRY_MS = 500;

// Paid: the number comes first, because someone behind the counter is waiting to see it. Then the itemised receipt.
export function SalePaid({
  sale: first,
  guest,
  offer = null,
  outcome = null,
}: {
  sale: TillSale;
  guest?: { email: string } | null;
  // Known right after paying, not when the receipt is opened again.
  offer?: OrderReward | null;
  outcome?: RewardOutcome | null;
}) {
  const [sale, setSale] = useState(first);
  const done = sale.status === "PAID";
  const used = sale.reward && !isZero(sale.reward.used) ? sale.reward.used : null;
  // Covered by what was paid ahead alone, that is what was paid.
  const allAhead = sale.paidWith === "PREPAID";
  const ahead = allAhead ? null : sale.prepaid;
  const paid = [ahead, used].reduce((left: Money, part) => (part ? afterReward(left, part) : left), sale.total);
  const free = isZero(paid);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    window.scrollTo({ top: 0 });
    heading.current?.focus({ preventScroll: true });
  }, []);
  // The number exists only once jwallet has the payment on record, so ask until it is there.
  useEffect(() => {
    if (done) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const read = async () => {
      const found = await graphql<TillSaleData, { code: string }>(TILL_SALE_QUERY, { code: first.code }).catch(() => null);
      if (stopped) return;
      if (found?.tillSale?.status === "PAID") setSale(found.tillSale);
      else timer = setTimeout(read, RETRY_MS);
    };
    void read();
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [done, first.code]);

  return (
    <div className="@container">
      <div className="grid items-start gap-x-16 gap-y-7 @3xl:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)] @3xl:grid-rows-[auto_1fr]">
        {/* Held up to whoever is behind the counter, so the colour and the number do the talking. */}
        <section className="bg-paid flex flex-col items-center rounded-[1.75rem] px-6 py-9 text-center" aria-live="polite">
          <span aria-hidden className={PAID_TICK}>
            <Check />
          </span>
          <h1 ref={heading} tabIndex={-1} className="font-display mt-5 text-[2.75rem] leading-[1.04] outline-none">
            Paid {done && (free ? "with your reward" : formatMoney(paid))}
          </h1>
          <p className="mt-2">
            to {sale.merchantName}
            {sale.paidAt && (
              <>
                , <Time at={new Date(sale.paidAt).getTime() / 1000} />
              </>
            )}
          </p>
          {sale.confirmation ? (
            <div className="mt-6 w-full border-t border-current/20 pt-5">
              <p>If they ask, show them this number</p>
              <p data-testid="confirmation" className="tabular mt-1 text-7xl font-[650] tracking-[0.08em] [text-indent:0.08em] big-text:text-[14vw]">
                {sale.confirmation}
              </p>
            </div>
          ) : (
            <Loader2 className="mx-auto mt-6 size-6 animate-spin" aria-label="Getting your receipt" />
          )}
        </section>
        <div className="min-w-0 @3xl:col-start-2 @3xl:row-span-2 @3xl:row-start-1">
          <PaidReward orderId={sale.orderId} name={sale.merchantName} ask={allAhead && !guest} offer={offer} outcome={outcome} email={guest?.email} />
        </div>
        <div className="min-w-0 space-y-6">
          {done && (
            <ReceiptLines
              rows={[
                ...(sale.soldAt ? [["At", sale.soldAt] as [string, string]] : []),
                ...sale.lines.map((line): [string, string] => [lineName(line), formatMoney(lineTotal(line))]),
                ...(sale.discount
                  ? [
                      ...(sale.taxAdded ? [[taxName(sale.taxes), formatMoney(taxOnTop(sale))] as [string, string]] : []),
                      [sale.discount.code, `−${formatMoney(sale.discount.amount)}`] as [string, string],
                      ...taxRows(sale),
                    ]
                  : taxRows(sale, sale.taxAdded)),
                ...(sale.tip && sale.tip.amountMinor !== "0" ? [["Tip", formatMoney(sale.tip)] as [string, string]] : []),
                ...(ahead ? [[guest ? "Gift card" : "Paid ahead", `−${formatMoney(ahead)}`] as [string, string]] : []),
                ...(used ? [["Your reward", `−${formatMoney(used)}`] as [string, string]] : []),
                ...(sale.paidWith && !free ? [["Paid with", PAID_WITH[sale.paidWith.toLowerCase() as keyof typeof PAID_WITH]] as [string, string]] : []),
              ]}
              total={["Paid", formatMoney(paid)]}
              reference={sale.orderId ?? sale.code}
            />
          )}
          <p className="text-muted-foreground text-pretty">
            {guest?.email ? `Your receipt is on its way to ${guest.email}. This page keeps it too.` : "This page is your receipt. Keep the address to see it again."}
          </p>
          <Button asChild size="xl" className="h-auto min-h-14 w-full whitespace-normal">
            <Link href="/wallet">
              {guest ? "Get a wallet and pay in one tap next time" : "Back to your wallet"} <ArrowRight />
            </Link>
          </Button>
          {done && sale.orderId && !guest && <PrepaidHere orderId={sale.orderId} name={sale.merchantName} />}
          {done && !guest && sale.orderId && <HearFromShop orderId={sale.orderId} />}
        </div>
      </div>
    </div>
  );
}
