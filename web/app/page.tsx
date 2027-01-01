import type { Metadata, Viewport } from "next";
import Image from "next/image";
import { CollectedWidget } from "@/components/home/CollectedWidget";
import { Film } from "@/components/home/Film";
import { FreeOne } from "@/components/home/FreeOne";
import { PayingHero } from "@/components/home/PayingHero";
import { ShopRow } from "@/components/home/ShopRow";
import { ShopWallet } from "@/components/home/ShopWallet";
import { StampPhone } from "@/components/home/StampPhone";
import { Actions } from "@/components/site/Actions";
import { AlwaysLight } from "@/components/shell/ThemeProvider";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { shared } from "@/lib/share";

// Written for one reader: the owner of a shop, whatever it sells. One idea, the same as the film's: big chains have an app
// that keeps people coming back, and now every shop can. Everything claimed here is something the app does today.
// It is always in daylight (AlwaysLight), like its pictures, and opens on the moment of paying. Every section has one large
// thing or one block of colour: a photograph, the colour of the shop in hand, pale sage, one big figure on navy.

export const viewport: Viewport = { themeColor: "#dfe4dd" };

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

const TITLE = "font-display text-[2.5rem] leading-[1.02] tracking-[-0.035em] text-balance md:text-[4rem]";
const WIDE = "mx-auto w-full max-w-6xl px-5";

export default function Home() {
  return (
    <div className="flex min-h-dvh flex-col overflow-x-clip">
      <AlwaysLight />
      <PublicHeader over="picture" />
      <main className="flex-1">
        <PayingHero>
          <h1>
            {/* Three lines, one sentence. */}
            <span>Big chain </span>
            <span>loyalty, for </span>
            <span>every shop.</span>
          </h1>
          <p>Customers pay, earn and order ahead, all in one.</p>
          <Actions className="paying-ways" />
          <Film className="paying-film" />
        </PayingHero>

        {/* The same moment, at a counter. */}
        <section aria-labelledby="how" className="py-20 md:py-32">
          <div className={`${WIDE} grid items-center gap-x-20 gap-y-10 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.02fr)]`}>
            <Image
              src="/art/photos/regular-paying.webp"
              width={1400}
              height={1747}
              sizes="(min-width: 72rem) 34rem, (min-width: 64rem) 45vw, 100vw"
              alt="A phone at a shop's counter says Paid, 8 dollars, your next visit is on us. Beside it stands a small sign with the shop's code to scan."
              className="aspect-[4/5] w-full rounded-[1.75rem] object-cover max-lg:order-2"
            />
            <div className="contents lg:block">
              <h2 id="how" className={TITLE}>
                Turn <span className="whitespace-nowrap">first-time</span> customers into regulars.
              </h2>
              <ol className="max-lg:order-3 lg:mt-12">
                {STEPS.map(([title, body], i) => (
                  <li key={title} className="reveal grid grid-cols-[3.5rem_1fr] border-t py-6">
                    <span aria-hidden className="font-display tabular text-primary text-[2.1rem] leading-8">
                      {i + 1}
                    </span>
                    <div>
                      <h3 className="text-xl font-semibold tracking-tight">{title}</h3>
                      <p className="text-muted-foreground mt-1.5 max-w-md text-lg text-pretty">{body}</p>
                    </div>
                  </li>
                ))}
              </ol>
            </div>
          </div>
        </section>

        <section aria-labelledby="any" className="pb-20 md:pb-32">
          <div className={`${WIDE} md:-mb-12`}>
            <h2 id="any" className={TITLE}>
              For any kind of shop.
            </h2>
          </div>
          <ShopRow />
        </section>

        <StampPhone>
          <h2 className={TITLE}>Pay, and the stamp lands by itself.</h2>
          <p className="mt-6 max-w-md text-lg text-pretty md:text-xl">Pick a shop on the phone, tap Pay, and fill the card. The next one comes off the price on its own, so nobody at the counter has to ask.</p>
        </StampPhone>

        <section aria-labelledby="counter" className="pb-24 md:pb-32">
          {/* The real till, on a tablet. The words lie on the empty wall, or above the picture on a phone. */}
          <div className="relative overflow-clip max-lg:flex max-lg:flex-col-reverse">
            <Image
              src="/art/photos/counter.webp"
              width={2048}
              height={1152}
              sizes="(min-width: 64rem) 100vw, 180vw"
              alt="A tablet on a shop's counter shows the till: eight things to sell with their photographs, and a sale of three items ready to charge at $14.30."
              className="max-lg:ml-[-72vw] max-lg:w-[178vw] max-lg:max-w-none lg:max-h-[58rem] lg:min-h-[40rem] lg:w-full lg:object-cover lg:object-right"
            />
            <div className="z-1 px-5 pt-20 pb-10 lg:absolute lg:top-[14%] lg:left-[max(1.25rem,calc(50vw-34.75rem))] lg:w-[30vw] lg:max-w-[27rem] lg:p-0">
              <h2 id="counter" className={TITLE}>
                Everything behind the counter.
              </h2>
              <p className="mt-6 max-w-sm text-lg text-pretty text-[#3b413c]">Payments, rewards and your till in one place, on what you already own.</p>
            </div>
          </div>
          <div className={`${WIDE} mt-16 grid items-end gap-16 md:mt-24 lg:grid-cols-[1fr_32rem] lg:gap-20`}>
            <Points points={COUNTER.slice(0, 3)} className="max-w-md" />
            <CollectedWidget />
          </div>
          <Points points={COUNTER.slice(3)} className={`${WIDE} mt-14 gap-x-12 sm:grid-cols-2 lg:grid-cols-3`} />
        </section>

        {/* The customer's reasons, or nobody would come back for the second stamp. */}
        <section aria-labelledby="customers" className="bg-[#e6ece3] py-24 md:py-32">
          <div className={`${WIDE} grid items-center gap-16 lg:grid-cols-[1fr_30rem] lg:gap-20`}>
            <div>
              <h2 id="customers" className={TITLE}>
                Every shop&rsquo;s card, in one place.
              </h2>
              <Points points={CUSTOMERS} className="mt-10 max-w-md md:mt-14" />
            </div>
            <ShopWallet />
          </div>
        </section>

        {/* What it costs, in the shop's own numbers. */}
        <section className="dark bg-navy py-24 md:py-32">
          <div className={WIDE}>
            <FreeOne />
            <p className="text-muted-foreground mt-12 max-w-3xl text-sm text-pretty">
              Card fee is the usual US online rate, 2.9% + 30¢ a sale, as published by Stripe, Square Plus and Shopify Basic in December 2026. A visit paid from a
              jwallet balance costs you 1.5%.
            </p>
          </div>
        </section>
      </main>

      <PublicFooter picture />
    </div>
  );
}

function Points({ points, className }: { points: readonly (readonly [string, string])[]; className?: string }) {
  return (
    <dl className={`grid gap-y-9 ${className ?? ""}`}>
      {points.map(([title, body]) => (
        <div key={title}>
          <dt className="text-xl font-semibold tracking-tight">{title}</dt>
          <dd className="text-muted-foreground mt-1.5 max-w-sm text-lg text-pretty">{body}</dd>
        </div>
      ))}
    </dl>
  );
}
