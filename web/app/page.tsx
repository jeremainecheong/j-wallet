import type { Metadata } from "next";
import { CollectedWidget } from "@/components/home/CollectedWidget";
import { CoinRow } from "@/components/home/CoinRow";
import { Film } from "@/components/home/Film";
import { FreeOne } from "@/components/home/FreeOne";
import { HeroCoin } from "@/components/home/HeroCoin";
import { StampPhone } from "@/components/home/StampPhone";
import { Actions } from "@/components/site/Actions";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { shared } from "@/lib/share";
import { cn } from "@/lib/utils";

// Written for one reader: the owner of a shop, whatever it sells. One idea, the same as the film's: big chains have an app
// that keeps people coming back, and now every shop can. Everything claimed here is something the app does today.
// There is one picture, the coin; everything else is type, lines and white space.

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

const CUSTOMERS = [
  ["Nothing to install", "They scan the code and pay. No app for each shop, no paper card, no phone number to give."],
  ["Every way of paying earns", "By card or from a balance, the stamp lands either way, and the free one comes off by itself."],
  ["All their shops together", "They see how far each card is and what waits at which shop, and split a bill to the cent."],
] as const;

const TITLE = "font-display text-[2.15rem] leading-[1.08] text-balance md:text-[2.9rem]";

export default function Home() {
  return (
    <div className="flex min-h-dvh flex-col overflow-x-clip">
      <PublicHeader />
      <main className="mx-auto w-full max-w-6xl flex-1 px-5">
        <section className="grid items-center gap-x-10 gap-y-14 pt-14 pb-24 md:pt-20 md:pb-32 lg:grid-cols-[1fr_35rem] lg:pt-14">
          <div className="max-lg:text-center">
            <h1 className="font-display rise-in text-[3.1rem] leading-[0.98] tracking-[-0.05em] text-balance max-[22rem]:text-[2.5rem] sm:text-7xl lg:text-[5.4rem]">
              Big chain loyalty, for every shop.
            </h1>
            <p className="rise-in text-muted-foreground mt-6 max-w-md text-lg text-pretty max-lg:mx-auto md:mt-8 md:text-xl" style={{ "--i": 1 } as React.CSSProperties}>
              Customers pay, earn and order ahead, all in one. No paper cards, and no app to build.
            </p>
            <div className="rise-in mt-8 md:mt-10" style={{ "--i": 2 } as React.CSSProperties}>
              <Actions className="max-lg:justify-center" />
              <Film className="mt-5" />
            </div>
          </div>
          <HeroCoin />
        </section>

        <section aria-labelledby="how" className="grid items-center gap-16 border-t py-20 md:py-32 lg:grid-cols-2 lg:gap-24">
          <div>
            <h2 id="how" className={TITLE}>
              Turn first-time customers into regulars.
            </h2>
            <ol className="mt-10 md:mt-14">
              {STEPS.map(([title, body], i) => (
                <li key={title} className="grid grid-cols-[2.5rem_1fr] border-t py-6">
                  <span aria-hidden className="tabular text-muted-foreground leading-7">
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

        {/* The customer's reasons, or nobody would come back for the second stamp. The one dark place on the page. */}
        <section aria-labelledby="customers" className="relative left-1/2 w-screen -translate-x-1/2 overflow-clip bg-neutral-950 py-20 text-white md:py-32">
          <CoinRow />
          <div className="mx-auto max-w-6xl px-5 pt-14 md:pt-20">
            <h2 id="customers" className={TITLE}>
              Every shop&apos;s card, in one place.
            </h2>
            <Points points={CUSTOMERS} dark />
          </div>
        </section>

        <section className="py-20 md:py-32">
          <FreeOne />
          <p className="text-muted-foreground mt-10 max-w-3xl text-xs text-pretty">
            Card fee is the usual US online rate, 2.9% + 30¢ a sale, as published by Stripe, Square Plus and Shopify Basic in December 2026. A visit paid from a
            jwallet balance costs you 1.5%.
          </p>
        </section>

        <section aria-labelledby="counter" className="border-t py-20 md:py-32">
          <div className="grid gap-14 lg:grid-cols-[25rem_1fr] lg:gap-24">
            <div>
              <h2 id="counter" className={TITLE}>
                Everything behind the counter.
              </h2>
              <p className="text-muted-foreground mt-5 max-w-sm text-[1.05rem] text-pretty">Payments, rewards and your till in one place, on what you already own.</p>
            </div>
            <CollectedWidget />
          </div>
          <Points points={COUNTER} />
        </section>
      </main>

      <PublicFooter />
    </div>
  );
}

function Points({ points, dark = false }: { points: readonly (readonly [string, string])[]; dark?: boolean }) {
  return (
    <dl className="mt-10 grid gap-x-12 gap-y-9 sm:grid-cols-2 md:mt-16 lg:grid-cols-3">
      {points.map(([title, body]) => (
        <div key={title}>
          <dt className="text-lg font-semibold tracking-tight">{title}</dt>
          <dd className={cn("mt-1.5 max-w-xs text-pretty", dark ? "text-white/65" : "text-muted-foreground")}>{body}</dd>
        </div>
      ))}
    </dl>
  );
}
