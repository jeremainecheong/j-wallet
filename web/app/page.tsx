import type { Metadata } from "next";
import Image from "next/image";
import { CollectedWidget } from "@/components/home/CollectedWidget";
import { Film } from "@/components/home/Film";
import { FreeOne } from "@/components/home/FreeOne";
import { PayTabs } from "@/components/home/PayTabs";
import { StampPhone } from "@/components/home/StampPhone";
import { StrikeCoin } from "@/components/home/StrikeCoin";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { Actions } from "@/components/site/Actions";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { shared } from "@/lib/share";

// Written for one reader: the owner of a shop, whatever it sells. One idea, the same as the film's: big chains have an app
// that keeps people coming back, and now every shop can. Everything claimed here is something the app does today.
// The photographs in public/art/money-* are clean plates; every word and control is real HTML. The hero and the closing
// band have fixed light and dark tones, so they keep their own text colours in either theme.

export const metadata: Metadata = {
  title: { absolute: "jwallet: big chain loyalty, for every shop" },
  ...shared("jwallet: big chain loyalty, for every shop", "Customers pay, earn and order ahead, all in one. Turn first-time customers into regulars, with no paper cards and no app to build."),
};

const STEPS = [
  ["Choose what regulars get", "Every 10th visit free, or some money back on each one. You set it, and you can change it any time."],
  ["Put your code on the counter", "Customers scan it and pay on their phone, by card or from a balance. Nothing to install, and no account needed."],
  ["They come back for the rest", "Every way of paying earns the stamp. Someone new types an email to keep theirs, and the free one is waiting when the card is full."],
] as const;

const COUNTER = [
  ["See if it works", "How many first-time customers came back within 30 days, and what the rewards cost you."],
  ["Bring back the quiet ones", "A message goes out by itself when someone stops coming, if they said you may write."],
  ["A till on any tablet", "Ring up a sale, add a tip, and let everyone on the team sign in with four digits."],
  ["Order ahead", "Your own online store. They pick a time, and you call out the number."],
  ["Passes and memberships", "Eight classes a month, or a wash a week. Members show it on their phone at the counter."],
  ["Paid into your bank", "Each payout lists the sales, refunds and fees inside it."],
] as const;

export default function Home() {
  return (
    <div className="relative flex min-h-dvh flex-col">
      <PublicHeader onPhoto />
      <main className="flex-1">
        <section className="relative isolate overflow-clip bg-[#e2e1df] text-neutral-950">
          <Image src="/art/money-hero.webp" alt="" fill priority sizes="100vw" className="-z-10 object-cover object-[center_62%]" />
          <div className="relative z-10 mx-auto flex max-w-6xl flex-col items-center px-5 pt-28 text-center md:pt-32">
            <h1 className="font-display rise-in max-w-4xl text-[2.6rem] leading-[1.03] text-balance max-[22rem]:text-[2.2rem] sm:text-6xl md:text-[4.75rem]">
              Big chain loyalty, for every shop.
            </h1>
            <p className="rise-in mt-6 max-w-xl text-lg text-balance text-neutral-800 md:text-xl" style={{ "--i": 1 } as React.CSSProperties}>
              Big chains have an app that keeps people coming back. Now your shop has one too. Customers pay, earn and order ahead, all in one.
            </p>
            <div className="rise-in mt-8" style={{ "--i": 2 } as React.CSSProperties}>
              <Actions className="justify-center" />
            </div>

            <div className="rise-in mt-12 mb-16 w-full max-w-4xl md:mt-14 md:mb-24" style={{ "--i": 3 } as React.CSSProperties}>
              <Film />
            </div>
          </div>

          <div className="pointer-events-none absolute inset-x-0 bottom-0 h-24 bg-gradient-to-t from-[#141414] to-transparent" />
        </section>

        <section aria-labelledby="how" className="reveal mx-auto grid max-w-6xl items-center gap-14 px-5 pt-24 md:pt-32 lg:grid-cols-[1fr_38.5rem] lg:gap-10">
          <div>
            <h2 id="how" className="font-display text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">
              Turn first-time customers into regulars.
            </h2>
            <ol className="mt-9 grid gap-7">
              {STEPS.map(([title, body], i) => (
                <li key={title} className="flex gap-5 border-t pt-4">
                  <span aria-hidden className="tabular text-muted-foreground text-sm leading-7">
                    {i + 1}
                  </span>
                  <div>
                    <h3 className="text-lg font-semibold tracking-tight">{title}</h3>
                    <p className="text-muted-foreground mt-1 max-w-md text-pretty">{body}</p>
                  </div>
                </li>
              ))}
            </ol>
          </div>
          <StampPhone />
        </section>

        <section className="reveal mx-auto max-w-6xl px-5 pt-24 md:pt-32">
          <FreeOne />
          <p className="text-muted-foreground mt-4 px-1 text-xs text-pretty">
            Card fee is the usual US online rate, 2.9% + 30¢ a sale, as published by Stripe, Square Plus and Shopify Basic in December 2026. A visit paid from a
            jwallet balance costs you 1.5%.
          </p>
        </section>

        {/* The customer's reasons, or nobody would come back for the second stamp. */}
        <section className="reveal mx-auto grid max-w-6xl items-center gap-12 px-5 py-24 md:grid-cols-[46fr_54fr] md:gap-16 md:py-32">
          <div>
            <p className="text-muted-foreground mb-8 text-[1.05rem]">Why your customers will like it</p>
            <PayTabs />
          </div>
          <div className="relative pb-14 max-[24rem]:pt-20 md:pb-10" aria-hidden>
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
              name="Fern & Field"
              coin={<ReceiptCoin name="Fern & Field" />}
              amount="$0.00"
              rows={[
                ["Soap and a card", "$8.00"],
                ["8th visit", "−$8.00"],
              ]}
              reference="JW 1004 0800"
              stamp="On us"
            />
          </div>
        </section>

        <section className="reveal mx-auto max-w-6xl px-5 pb-24 md:pb-32">
          <div className="flex flex-col justify-between gap-4 md:flex-row md:items-end">
            <h2 className="font-display text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">Everything behind the counter.</h2>
            <p className="text-muted-foreground max-w-sm text-[1.05rem] text-pretty md:pb-2 md:text-right">Payments, rewards and your till in one place, on what you already own.</p>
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
