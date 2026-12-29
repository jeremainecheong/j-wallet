"use client";

import { useState } from "react";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { formatMoney } from "@/lib/money";
import { cents, feeOn, PRICE_LIST, TYPICAL_CARD } from "@/lib/pricing";
import { PlayPhone, SHOPS, type Shop } from "./PlayPhone";

const usd = (minor: number) => formatMoney({ amountMinor: String(minor), currency: "USD" });

// The whole pitch in one gesture: tap a shop on the customer's phone and the shop's side of the sale prints beside it.
export function HeroSale() {
  const [sale, setSale] = useState<{ shop: Shop; count: number }>({ shop: SHOPS[0], count: 0 });
  const { shop, count } = sale;
  const fee = feeOn(shop.minor, PRICE_LIST[0].rates.wallet);
  return (
    <div className="relative mx-auto w-fit">
      <PlayPhone onPay={(paid) => setSale((last) => ({ shop: paid, count: last.count + 1 }))} />
      <div
        key={count}
        aria-live="polite"
        className={`${count > 0 ? "view-in" : ""} relative mx-auto -mt-5 w-68 text-left lg:absolute lg:top-28 lg:left-[calc(100%-0.25rem)] lg:mt-0`}
      >
        <ReceiptPaper
          className="rotate-2"
          name={`${shop.name} keeps`}
          coin={<ReceiptCoin name={shop.name} />}
          amount={usd(shop.minor - fee)}
          rows={[
            ["Sale", usd(shop.minor)],
            ["Cost with jwallet", cents(fee)],
            ["Usual cost by card", cents(feeOn(shop.minor, TYPICAL_CARD))],
          ]}
          reference={`JW ${1004 + count} ${shop.minor}`}
        />
      </div>
    </div>
  );
}
