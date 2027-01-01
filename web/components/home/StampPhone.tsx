"use client";

import { useRef, useState } from "react";
import { ShopMark } from "@/components/brand/ShopMark";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { StampCard } from "@/components/rewards/StampCard";
import type { RewardProgram } from "@/graphql/rewards";
import { formatMoney, type Money } from "@/lib/money";
import { burst } from "@/lib/motion/burst";
import { calm } from "@/lib/motion/calm";
import { afterReward, atMost, earning, isZero, offerText, stampsNeeded } from "@/lib/rewards";
import { shopLook } from "@/lib/shopLook";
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
    name: "Fern & Field",
    short: "Home goods",
    item: "Soap and a card",
    price: usd(800),
    program: stamps(8, 800),
    start: { visits: 5, stamps: 5, credit: usd(0) },
  },
  {
    name: "Ash & Comb Barbers",
    short: "Barber",
    item: "Haircut",
    price: usd(3_200),
    program: stamps(6, 3_200),
    start: { visits: 3, stamps: 3, credit: usd(0) },
  },
  {
    name: "Northside Books",
    short: "Books",
    item: "A Year of Small Boats",
    price: usd(1_599),
    program: { ...stamps(0, 0), kind: "CASHBACK", every: null, rewardAmount: null, percentBps: 500 },
    start: { visits: 3, stamps: 0, credit: usd(126) },
  },
];

// What the phone stands on, and the words beside it: a colour for each shop.
const GROUND: Record<string, React.CSSProperties> = {
  "Fern & Field": { background: "#97a58e", color: "#161a17" },
  "Ash & Comb Barbers": { background: "#1f2e4a", color: "#ffffff" },
  "Northside Books": { background: "#f7e8ae", color: "#161a17" },
};

type Paid = { shop: Shop; amount: Money; free: boolean };

const add = (a: Money, b: Money): Money => ({ ...a, amountMinor: String(Number(a.amountMinor) + Number(b.amountMinor)) });

// The whole idea in one gesture: pay, and the shop's stamp lands; fill the card, and the next one is free. The sums are the
// real ones from lib/rewards. Sample money that lives only on this page. The stamp beside the phone is the real thing (a
// picture from design/paying/objects.py): press Pay, or the card itself, and it comes over and leaves the shop's mark.
export function StampPhone({ children }: { children: React.ReactNode }) {
  const [at, setAt] = useState(0);
  const [cards, setCards] = useState(() => SHOPS.map((shop) => shop.start));
  const [last, setLast] = useState<Paid | null>(null);
  const shop = SHOPS[at];
  const card = cards[at];
  const look = shopLook(shop.name);
  const used = atMost(card.credit, shop.price);
  const due = afterReward(shop.price, used);
  const free = isZero(due);
  const shown = last?.shop === shop ? last : null;
  const face = useRef<HTMLDivElement>(null);
  const tool = useRef<HTMLImageElement>(null);

  const pay = () => {
    if (shop.program.every && !free) press(tool.current, face.current, card.stamps);
    const earned = earning(shop.program, card.stamps, due);
    const credit = afterReward(card.credit, used);
    const next = { visits: card.visits + 1, stamps: earned?.stamps ?? card.stamps, credit: earned ? add(credit, earned.credit) : credit };
    setCards((all) => all.map((each, i) => (i === at ? next : each)));
    setLast({ shop, amount: due, free });
    if (isZero(card.credit) && shop.program.every && !isZero(next.credit)) setTimeout(() => burst(face.current, [look.ink, "#455d49", "#c6d8e6", "#ffffff"]), calm() ? 0 : HIT + 120);
  };

  return (
    <section aria-label="Try paying with sample money" className="overflow-clip pt-20 transition-colors duration-500 md:pt-28" style={GROUND[shop.name]}>
      <div className="mx-auto grid w-full max-w-6xl items-center gap-14 px-5 lg:grid-cols-[1fr_24rem] lg:gap-20">
        <div className="lg:pb-28">{children}</div>
        {/* It stands on the lower edge of the block, which cuts it off. */}
        <div className="relative mx-auto -mb-10 w-full max-w-[24rem] rounded-[3.4rem] bg-[#0f1210] p-2.5 text-left shadow-[inset_0_0_0_1.5px_#ffffff38,0_40px_60px_-28px_#161a1799]">
          {/* eslint-disable-next-line @next/next/no-img-element -- small, and moved by script */}
          <img ref={tool} src="/art/objects/stamp-tool.webp" width={418} height={638} alt="" loading="lazy" draggable={false} className="stamp-tool" />
      <div className="rounded-[2.8rem] bg-[#f5f6f4] p-2.5 pb-16 text-[#161a17]">
        <div aria-hidden className="flex items-center justify-between px-6 pt-1.5 text-sm font-semibold">
          <span>9:41</span>
          <span className="h-6 w-22 rounded-full bg-[#0f1210]" />
          <span className="h-3 w-6 rounded-[4px] bg-current" />
        </div>
        <div className="mt-5 grid grid-cols-3 gap-1">
          {SHOPS.map((each, i) => (
            <button
              key={each.name}
              type="button"
              aria-pressed={i === at}
              onClick={() => setAt(i)}
              className="pressable flex flex-col items-center gap-2 rounded-2xl py-2.5 text-sm font-medium outline-none focus-visible:ring-[3px] focus-visible:ring-[#62735d] aria-pressed:bg-white aria-pressed:shadow-[0_6px_16px_-10px_#161a17]"
            >
              <ShopMark name={each.name} className="size-12 text-lg" />
              {each.short}
            </button>
          ))}
        </div>

        {/* The shop's own card, as it looks in the wallet. */}
        <div
          key={shop.name}
          ref={face}
          // A shortcut for a mouse or a thumb; the button under it does the same.
          onClick={pay}
          className={cn("view-in relative mt-3 rounded-[1.6rem] p-5 shadow-[inset_0_1px_#ffffff73]", shop.program.every && !free ? "cursor-stamp" : "cursor-card")}
          style={{ background: look.card, color: look.ink, "--ground": look.card, "--stamp-delay": `${HIT}ms` } as React.CSSProperties}
        >
          <p className="text-xl leading-tight font-semibold tracking-tight">{shop.name}</p>
          <p className="mt-1 text-[0.95rem]">{offerText(shop.program)}</p>
          <div className="mt-5 flex h-34 items-center">
            {shop.program.every ? (
              <StampCard name={shop.name} every={shop.program.every} stamps={card.stamps} next fresh={shown !== null && !shown.free} full={!isZero(card.credit)} size="large" className="w-full" />
            ) : (
              <p>
                <RollingMoney amount={card.credit} className="text-[4rem] leading-none font-figure big-text:text-[15vw]" />
                <span className="mt-2 block text-[0.95rem]">to spend here</span>
              </p>
            )}
          </div>
          <p role="status" className="mt-3 flex min-h-12 items-center text-[1.05rem] font-semibold tracking-tight text-pretty">
            {line(shop, card, shown)}
          </p>
        </div>

        <div className="mt-4 flex items-baseline justify-between gap-3 px-3">
          <span>{shop.item}</span>
          <span className="tabular text-lg font-semibold">
            {!isZero(used) && <s className="mr-2 font-normal text-[#59605a]">{formatMoney(shop.price)}</s>}
            {formatMoney(due)}
          </span>
        </div>
        <button
          type="button"
          onClick={pay}
          className="cursor-card pressable mt-3 h-14 w-full rounded-full bg-[#455d49] text-lg font-semibold text-white outline-none hover:bg-[#3a4f3e] focus-visible:ring-[3px] focus-visible:ring-[#62735d] focus-visible:ring-offset-2"
        >
          {free ? "Get it free" : `Pay ${formatMoney(due)}`}
        </button>
      </div>
        </div>
      </div>
    </section>
  );
}

// When the stamp touches the card, in milliseconds after the press.
const HIT = 430;

// The stamp leaves its place beside the phone, comes down on the next free place of the card, and goes back.
function press(tool: HTMLElement | null, face: HTMLElement | null, place: number) {
  const slot = face?.querySelector('[role="img"]')?.children[place];
  if (!tool || !face || !slot || calm()) return;
  tool.getAnimations().forEach((each) => each.cancel());
  const [from, to] = [tool.getBoundingClientRect(), slot.getBoundingClientRect()];
  // Its foot is as wide as the place it marks, and a little more.
  const size = (to.width * 1.3) / from.width;
  const x = to.left + to.width / 2 - (from.left + from.width / 2);
  const y = to.bottom + to.height * 0.12 - from.bottom;
  const over = (lift: number, turn: number, squash = 1) => `translate(${x}px, ${y - lift}px) rotate(${turn}deg) scale(${size}, ${size * squash})`;
  tool.animate(
    [
      { transform: "none", easing: "cubic-bezier(0.5, 0, 0.2, 1)" },
      { transform: over(to.height * 1.5, -9), offset: 0.3, opacity: 1, easing: "cubic-bezier(0.6, 0, 0.9, 0.4)" },
      { transform: over(0, 0, 0.95), offset: 0.43, opacity: 1 },
      { transform: over(0, 0), offset: 0.55, opacity: 1, easing: "cubic-bezier(0.3, 0, 0.2, 1)" },
      { transform: over(to.height * 1.4, 7), offset: 0.72, opacity: 1, easing: "cubic-bezier(0.5, 0, 0.1, 1)" },
      { transform: "none" },
    ],
    { duration: HIT / 0.43 },
  );
  face.animate([{ translate: "0 0" }, { translate: "0 4px" }, { translate: "0 0" }], { delay: HIT - 10, duration: 240, easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
}

function line({ program }: Shop, card: Card, last: Paid | null): string {
  if (!program.every) return last ? "Money back on every visit. It comes off next time." : "Tap pay. Some of it comes back.";
  if (!isZero(card.credit)) return "Card full. The next one is free.";
  if (last?.free) return "That one was free. A new card starts.";
  const left = stampsNeeded(program) - card.stamps;
  if (!last) return "Tap pay and see a stamp land.";
  return left === 1 ? "One more fills the card." : `${left} more fill the card.`;
}
