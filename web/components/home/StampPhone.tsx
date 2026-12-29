"use client";

import { useState } from "react";
import { Coin } from "@/components/brand/Coin";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { Award } from "@/components/icons";
import { StampCard } from "@/components/rewards/StampCard";
import { Wordmark } from "@/components/shell/Logo";
import type { RewardProgram } from "@/graphql/rewards";
import { formatMoney, type Money } from "@/lib/money";
import { afterReward, atMost, earning, isZero, offerText, ordinal, stampsNeeded } from "@/lib/rewards";
import { cn } from "@/lib/utils";

const usd = (minor: number): Money => ({ amountMinor: String(minor), currency: "USD" });
const stamps = (every: number, worth: number): RewardProgram => ({
  kind: "STAMPS",
  every,
  rewardAmount: usd(worth),
  percentBps: null,
  minPurchase: usd(300),
  expiryMonths: 6,
});

type Card = { visits: number; stamps: number; credit: Money };
type Shop = { name: string; short: string; item: string; price: Money; program: RewardProgram; start: Card };

// Each card starts nearly full, so a few taps show the whole of it.
const SHOPS: Shop[] = [
  {
    name: "Pearl & Pine Tea",
    short: "Bubble tea",
    item: "Brown sugar milk tea",
    price: usd(650),
    program: stamps(10, 650),
    start: { visits: 7, stamps: 7, credit: usd(0) },
  },
  {
    name: "Fern & Field Coffee",
    short: "Coffee",
    item: "Flat white and a bun",
    price: usd(800),
    program: stamps(8, 800),
    start: { visits: 4, stamps: 4, credit: usd(0) },
  },
  {
    name: "Marrow Street Bakery",
    short: "Bakery",
    item: "Sourdough, sliced",
    price: usd(850),
    program: { ...stamps(0, 0), kind: "CASHBACK", every: null, rewardAmount: null, percentBps: 500 },
    start: { visits: 3, stamps: 0, credit: usd(126) },
  },
];

type Paid = { shop: Shop; amount: Money; free: boolean };

const add = (a: Money, b: Money): Money => ({ ...a, amountMinor: String(Number(a.amountMinor) + Number(b.amountMinor)) });

// The whole idea in one gesture: pay, and the shop's stamp lands; fill the card, and the next one is free. The sums are the
// real ones from lib/rewards. Sample money that lives only on this page.
export function StampPhone() {
  const [at, setAt] = useState(0);
  const [cards, setCards] = useState(() => SHOPS.map((shop) => shop.start));
  const [last, setLast] = useState<Paid | null>(null);
  const shop = SHOPS[at];
  const card = cards[at];
  const used = atMost(card.credit, shop.price);
  const due = afterReward(shop.price, used);
  const free = isZero(due);
  const shown = last?.shop === shop ? last : null;

  const pay = () => {
    const earned = earning(shop.program, card.stamps, due);
    const credit = afterReward(card.credit, used);
    const next = { visits: card.visits + 1, stamps: earned?.stamps ?? card.stamps, credit: earned ? add(credit, earned.credit) : credit };
    setCards((all) => all.map((each, i) => (i === at ? next : each)));
    setLast({ shop, amount: due, free });
  };

  return (
    <div className="relative mx-auto w-fit">
      <section
        aria-label="Try paying with sample money"
        className="w-[20rem] rounded-[2.9rem] bg-white p-3 pb-6 text-left text-neutral-950 shadow-[0_40px_80px_-30px_oklch(0_0_0/0.6)] ring-1 ring-black/5 max-[22rem]:w-[17.5rem] sm:w-[22rem]"
      >
        <div aria-hidden className="flex items-center justify-between px-5 pt-2 text-xs font-semibold">
          <span>9:41</span>
          <span className="h-5 w-20 rounded-full bg-neutral-950" />
          <span className="h-2.5 w-5 rounded-sm bg-neutral-950" />
        </div>
        <div className="flex items-center justify-between px-3 pt-4">
          <Wordmark className="text-xl" />
          <p className="text-xs text-neutral-600">Your shops</p>
        </div>
        <div className="mt-3 grid grid-cols-3 gap-1 px-1">
          {SHOPS.map((each, i) => (
            <button
              key={each.name}
              type="button"
              aria-pressed={i === at}
              onClick={() => setAt(i)}
              className="pressable flex flex-col items-center gap-2 rounded-2xl py-2.5 text-xs font-medium outline-none focus-visible:ring-[3px] focus-visible:ring-neutral-400 aria-pressed:bg-neutral-100"
            >
              <Coin name={each.name} className="size-11 text-lg" />
              {each.short}
            </button>
          ))}
        </div>

        <div key={shop.name} className="view-in px-3 pt-5">
          <p className="text-lg leading-tight font-semibold tracking-tight">{shop.name}</p>
          <p className="mt-0.5 text-sm text-neutral-600">{offerText(shop.program)}</p>
          <div className="mt-4 flex h-26 items-center justify-center">
            {shop.program.every ? (
              <StampCard name={shop.name} every={shop.program.every} stamps={card.stamps} next full={!isZero(card.credit)} className="w-full" />
            ) : (
              <p className="text-center">
                <span className="tabular block text-[2.6rem] leading-none font-semibold tracking-tight">{formatMoney(card.credit)}</span>
                <span className="mt-2 block text-sm text-neutral-600">to spend here</span>
              </p>
            )}
          </div>
          <p role="status" className="mt-3 flex min-h-10 items-center gap-2 text-sm font-medium text-pretty">
            <Award className="size-5 shrink-0" aria-hidden />
            {line(shop, card, shown)}
          </p>
        </div>

        <div className="mt-3 flex items-baseline justify-between gap-3 border-t border-neutral-200 px-3 pt-4 text-sm">
          <span>{shop.item}</span>
          <span className="tabular font-semibold">
            {!isZero(used) && <s className="mr-2 font-normal text-neutral-600">{formatMoney(shop.price)}</s>}
            {formatMoney(due)}
          </span>
        </div>
        <button
          type="button"
          onClick={pay}
          className="pressable mt-4 h-13 w-full rounded-full bg-neutral-950 text-base font-semibold text-white outline-none hover:bg-neutral-800 focus-visible:ring-[3px] focus-visible:ring-neutral-400"
        >
          {free ? "Get it free" : `Pay ${formatMoney(due)}`}
        </button>
      </section>

      <div
        key={`${shop.name}${card.visits}`}
        className={cn(
          "relative mx-auto -mt-4 w-66 text-left lg:absolute lg:top-24 lg:left-[calc(100%-0.25rem)] lg:mt-0",
          shown && "view-in",
        )}
      >
        <ReceiptPaper
          className="rotate-2"
          name={`${ordinal(card.visits)} visit`}
          coin={<ReceiptCoin name={shop.name} />}
          amount={formatMoney(shown?.amount ?? shop.price)}
          rows={[
            ["Paid with", shown?.free ? "Your reward" : "Card"],
            shop.program.every ? ["Stamps", `${stampsNow(shop.program, card)} of ${stampsNeeded(shop.program)}`] : ["To spend here", formatMoney(card.credit)],
          ]}
          reference={`JW ${1004 + card.visits} ${shop.price.amountMinor}`}
          stamp={shown?.free ? "On us" : undefined}
        />
      </div>
    </div>
  );
}

const stampsNow = (program: RewardProgram, card: Card) => (isZero(card.credit) ? card.stamps : stampsNeeded(program));

function line({ program }: Shop, card: Card, last: Paid | null): string {
  if (!program.every) return last ? "Money back on every visit. It comes off next time." : "Tap pay. Some of it comes back.";
  if (!isZero(card.credit)) return "Card full. The next one is free.";
  if (last?.free) return "That one was free. A new card starts.";
  const left = stampsNeeded(program) - card.stamps;
  if (!last) return "Tap pay and see a stamp land.";
  return left === 1 ? "One more fills the card." : `${left} more fill the card.`;
}
