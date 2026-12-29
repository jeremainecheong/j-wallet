import type { Metadata } from "next";
import Image from "next/image";
import { CollectedWidget } from "@/components/home/CollectedWidget";
import { HeroSale } from "@/components/home/HeroSale";
import { PayTabs } from "@/components/home/PayTabs";
import { StrikeCoin } from "@/components/home/StrikeCoin";
import { YourMonth } from "@/components/home/YourMonth";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { Actions } from "@/components/site/Actions";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";

// Written for one reader: the owner of a small shop with regulars. One reason to choose it, in the first screen: a sale
// paid from a jwallet balance costs the shop far less than a card. Everything claimed here is something the app does.
// The photographs in public/art/money-* are clean plates; every word and control is real HTML. The hero and the closing
// band have fixed light and dark tones, so they keep their own text colours in either theme.

export const metadata: Metadata = {
  title: { absolute: "jwallet: keep more of every sale" },
  description: "A checkout for your shop and a wallet for your regulars. A $4.50 coffee costs you 7¢ when they pay from it, not 43¢ by card.",
};

const COUNTER = [
  ["Sell with a link", "Name a price, then send the link or print its QR code. Customers pay by card without signing up."],
  ["Refund in a click", "All of it or part of it, back to however they paid."],
  ["Answer a dispute", "Send your side of the story before the deadline, from the same page."],
  ["See it reach your bank", "Each payout lists the sales, refunds and fees inside it."],
  ["Bring your team", "Invite people and choose what each of them can do."],
  ["Receipts by email", "Customers get one for every payment and refund."],
] as const;

export default function Home() {
  return (
    <div className="relative flex min-h-dvh flex-col">
      <PublicHeader onPhoto />
      <main className="flex-1">
        <section className="relative isolate overflow-clip bg-[#e2e1df] text-neutral-950">
          <Image src="/art/money-hero.webp" alt="" fill priority sizes="100vw" className="-z-10 object-cover object-[center_62%]" />
          <div className="relative z-10 mx-auto flex max-w-6xl flex-col items-center px-5 pt-30 text-center md:pt-34">
            <h1 className="font-display rise-in text-[2.9rem] leading-[1.02] text-balance sm:text-6xl md:text-[5.25rem]">
              Keep more
              <br />
              of every sale.
            </h1>
            <p className="rise-in mt-6 max-w-xl text-lg text-balance text-neutral-800 md:text-xl" style={{ "--i": 1 } as React.CSSProperties}>
              A checkout for your shop and a wallet for your regulars. A $4.50 coffee costs you 7¢ when they pay from it, not 43¢ by card.
            </p>
            <div className="rise-in mt-8" style={{ "--i": 2 } as React.CSSProperties}>
              <Actions className="justify-center" />
            </div>

            <div className="rise-in mt-12 mb-14 md:mt-14 md:mb-16" style={{ "--i": 3 } as React.CSSProperties}>
              <HeroSale />
            </div>
          </div>

          <div className="pointer-events-none absolute inset-x-0 bottom-0 h-24 bg-gradient-to-t from-[#141414] to-transparent" />
        </section>

        <section className="reveal mx-auto max-w-6xl px-5 pt-24 md:pt-32">
          <YourMonth />
          <p className="text-muted-foreground mt-4 px-1 text-xs text-pretty">
            Card cost is the usual US online rate, 2.9% + 30¢ a sale, as published by Stripe, Square Plus and Shopify Basic in December 2026.
          </p>
        </section>

        {/* The customer's reasons, or nobody would keep a balance. */}
        <section className="reveal mx-auto grid max-w-6xl items-center gap-12 px-5 py-24 md:grid-cols-[46fr_54fr] md:gap-16 md:py-32">
          <div>
            <p className="text-muted-foreground mb-8 text-[1.05rem]">Why your regulars will use it</p>
            <PayTabs />
          </div>
          <div className="relative pb-14 md:pb-10" aria-hidden>
            <Image
              src="/art/money-coins.webp"
              alt=""
              width={1254}
              height={1254}
              sizes="(min-width: 768px) 560px, 100vw"
              className="aspect-[1/1.04] w-full rounded-[2rem] object-cover"
            />
            <ReceiptPaper
              className="absolute right-3 bottom-0 w-64 rotate-[5deg] md:-left-12 md:right-auto md:w-72 md:-rotate-6"
              name="Osteria Lume"
              coin={<ReceiptCoin name="Osteria Lume" />}
              amount="$64.00"
              rows={[
                ["Order", "#1004"],
                ["Paid with", "jwallet balance"],
              ]}
              reference="JW 1004 6400"
              stamp="Paid"
            />
          </div>
        </section>

        <section className="reveal mx-auto max-w-6xl px-5 pb-24 md:pb-32">
          <div className="flex flex-col justify-between gap-4 md:flex-row md:items-end">
            <h2 className="font-display text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">Everything behind the counter.</h2>
            <p className="text-muted-foreground max-w-sm text-[1.05rem] text-pretty md:pb-2 md:text-right">Cards and balances, in one place, with nothing to install.</p>
          </div>
          <div className="relative isolate mt-10 overflow-hidden rounded-[2rem] bg-neutral-900">
            <Image
              src="/art/money-notes.webp"
              alt=""
              width={1536}
              height={640}
              sizes="(min-width: 1152px) 1120px, 100vw"
              className="absolute inset-0 -z-10 h-full w-full object-cover object-left"
            />
            <div className="flex min-h-[34rem] items-end justify-center p-5 md:min-h-[30rem] md:items-center md:justify-end md:p-14">
              <CollectedWidget />
            </div>
          </div>
          <dl className="mt-12 grid gap-x-10 gap-y-9 sm:grid-cols-2 lg:grid-cols-3">
            {COUNTER.map(([title, body]) => (
              <div key={title} className="border-t pt-4">
                <dt className="font-semibold">{title}</dt>
                <dd className="text-muted-foreground mt-1.5 max-w-xs text-pretty">{body}</dd>
              </div>
            ))}
          </dl>
        </section>

        <section className="reveal mx-auto max-w-6xl px-5 pb-28 md:pb-36">
          <StrikeCoin />
        </section>
      </main>

      <PublicFooter />
    </div>
  );
}
