"use client";

import { LeatherWallet } from "@/components/wallet/LeatherWallet";
import type { RewardProgram, ShopReward } from "@/graphql/rewards";
import type { Money } from "@/lib/money";

const usd = (minor: number): Money => ({ amountMinor: String(minor), currency: "USD" });
const stamps = (every: number, worth: number): RewardProgram => ({ kind: "STAMPS", every, rewardAmount: usd(worth), percentBps: null, minPurchase: usd(300), expiryMonths: 6 });
const back: RewardProgram = { kind: "CASHBACK", every: null, rewardAmount: null, percentBps: 500, minPurchase: usd(0), expiryMonths: 6 };
const at = (merchantName: string, program: RewardProgram, have: number, credit = 0): ShopReward => ({
  merchantId: merchantName,
  merchantName,
  program,
  stamps: have,
  credit: usd(credit),
  visits: have,
  expiresAt: null,
});
const SHOPS = [
  at("Fern & Field", stamps(8, 800), 0, 800),
  at("Northside Books", back, 0, 154),
  at("Ash & Comb Barbers", stamps(6, 3_200), 3),
  at("Pearl & Pine Tea", stamps(8, 700), 5),
];

// The app's own wallet, with sample shops in it. The cards climb out of the leather as the page scrolls (shop-wallet in
// globals.css), and each one opens like it does in the app.
export function ShopWallet() {
  return (
    <div className="shop-wallet">
      <LeatherWallet rewards={SHOPS} holder="Ines Calder">
        <p className="text-[1.05rem] text-vault-muted">Available balance</p>
        <p className="tabular text-[16.6cqw] leading-none font-semibold tracking-[-0.055em]">$1,284.60</p>
        <p className="mt-4 mb-2 text-[1.05rem] text-pretty text-white">One wallet, one code to scan, and a card for every shop they go back to.</p>
      </LeatherWallet>
    </div>
  );
}
