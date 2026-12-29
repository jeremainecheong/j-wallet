"use client";

import { useState } from "react";
import { Coin } from "@/components/brand/Coin";
import { ArrowDownLeft, Plus, UserRound } from "@/components/icons";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { Wordmark } from "@/components/shell/Logo";
import { formatMoney } from "@/lib/money";

export const SHOPS = [
  { name: "Fern & Field Coffee", short: "Coffee", minor: 450 },
  { name: "Northside Books", short: "Books", minor: 1890 },
  { name: "Osteria Lume", short: "Dinner", minor: 6400 },
  { name: "Halfmoon Records", short: "Vinyl", minor: 3200 },
] as const;
export type Shop = (typeof SHOPS)[number];

type Row = { id: number; name: string; when: string; minor: number };
const START: Row[] = [
  { id: 0, name: "From Maya", when: "Today, 09:07", minor: 2000 },
  { id: 1, name: "Kettle & Crumb", when: "Yesterday", minor: -1275 },
  { id: 2, name: "Tide Swim Club", when: "Monday", minor: -2800 },
];

const usd = (minor: number) => formatMoney({ amountMinor: String(minor), currency: "USD" });
const signed = (minor: number) => `${minor < 0 ? "−" : "+"}${usd(Math.abs(minor))}`;

// A wallet to play with on the home page: tap a shop and it is paid. Sample money that lives only on this page.
export function PlayPhone({ onPay }: { onPay?: (shop: Shop) => void }) {
  const [balance, setBalance] = useState(128460);
  const [rows, setRows] = useState(START);
  const [note, setNote] = useState("");

  const move = (name: string, minor: number) => {
    setBalance((now) => now + minor);
    setRows((list) => [{ id: list[0].id + START.length, name, when: "Just now", minor }, ...list].slice(0, 3));
    setNote(minor < 0 ? `Paid ${name} ${usd(-minor)}` : `Added ${usd(minor)}`);
  };

  return (
    <section
      aria-label="Try the wallet with sample money"
      className="w-[20rem] rounded-[2.9rem] bg-white p-3 text-left text-neutral-950 shadow-[0_40px_80px_-30px_oklch(0_0_0/0.6)] ring-1 ring-black/5 sm:w-[22rem]"
    >
      <div aria-hidden className="flex items-center justify-between px-5 pt-2 text-xs font-semibold">
        <span>9:41</span>
        <span className="h-5 w-20 rounded-full bg-neutral-950" />
        <span className="h-2.5 w-5 rounded-sm bg-neutral-950" />
      </div>
      <div aria-hidden className="flex items-center justify-between px-3 pt-4">
        <Wordmark className="text-xl" />
        <UserRound className="size-5" />
      </div>
      <div className="bg-brand ring-foil sheen relative mt-3 overflow-hidden rounded-3xl p-5 text-white">
        <p className="text-xs text-white/75">Available balance</p>
        <RollingMoney amount={{ amountMinor: String(balance), currency: "USD" }} className="mt-2 text-[2.3rem] leading-none font-semibold tracking-tight" />
        <button
          type="button"
          onClick={() => move("Test funds", 5000)}
          className="pressable absolute right-4 bottom-4 flex h-9 items-center gap-1 rounded-full bg-white/15 pr-3 pl-2 text-sm font-medium outline-none hover:bg-white/25 focus-visible:ring-[3px] focus-visible:ring-white/60"
        >
          <Plus className="size-4" aria-hidden /> $50
        </button>
      </div>
      <p className="px-3 pt-5 text-sm font-semibold">Tap a shop to pay it</p>
      <div className="mt-3 grid grid-cols-4 gap-1 px-1">
        {SHOPS.map((shop) => (
          <button
            key={shop.name}
            type="button"
            disabled={balance < shop.minor}
            onClick={() => {
              move(shop.name, -shop.minor);
              onPay?.(shop);
            }}
            className="group flex flex-col items-center rounded-2xl py-2 text-xs font-medium outline-none focus-visible:ring-[3px] focus-visible:ring-neutral-400 disabled:opacity-40"
          >
            <span className="block transition-transform duration-300 ease-out-expo group-hover:-translate-y-1 group-active:translate-y-0.5 group-active:scale-90 motion-reduce:transition-none motion-reduce:group-hover:translate-y-0 motion-reduce:group-active:scale-none">
              <Coin name={shop.name} className="size-13 text-xl" />
            </span>
            <span className="mt-2">{shop.short}</span>
            <span className="tabular text-neutral-600">{usd(shop.minor)}</span>
            <span className="sr-only">, pay {shop.name}</span>
          </button>
        ))}
      </div>
      <p role="status" className="sr-only">
        {note}
      </p>
      <p className="px-3 pt-4 text-sm font-semibold">Activity</p>
      <ul className="h-48 overflow-clip px-3">
        {rows.map((row) => (
          <li key={row.id} className="row-in flex h-15 items-center gap-3">
            {row.minor > 0 ? (
              <span className="grid size-9 shrink-0 place-items-center rounded-full bg-neutral-100">
                <ArrowDownLeft className="size-4" aria-hidden />
              </span>
            ) : (
              <Coin name={row.name} className="size-9" />
            )}
            <span className="min-w-0 flex-1">
              <span className="block truncate text-sm font-medium">{row.name}</span>
              <span className="block text-xs text-neutral-600">{row.when}</span>
            </span>
            <span className="tabular text-sm font-medium">{signed(row.minor)}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}
